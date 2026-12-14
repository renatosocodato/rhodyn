export CtcLineageRecord, CtcFeatureRecord, CtcTiffImage, read_ctc_lineage, read_ctc_feature_csv,
       ctc_track_cell_id, ctc_sequence_replicate, ctc_lineage_coverage_issues,
       ctc_features_to_trajectory_records, ctc_lineage_to_trajectory_records,
       read_uncompressed_grayscale_tiff, ctc_mask_to_feature_records, write_trajectory_csv

struct CtcLineageRecord
    track_id::String
    start_frame::Int
    end_frame::Int
    parent_track_id::String
end

struct CtcFeatureRecord
    track_id::String
    frame::Int
    x::Float64
    y::Float64
    area::Float64
    intensity::Union{Float64,Nothing}
    sequence::String
end

struct CtcTiffImage
    width::Int
    height::Int
    bits_per_sample::Int
    pixels::Vector{Int}
end

const CTC_FEATURE_SIGNALS = ("speed","displacement","area","intensity")
const CTC_LINEAGE_SIGNALS = ("presence","track_age","normalized_track_age","duration")

function ctc_track_cell_id(track_id; sequence="")
    track, seq = strip(string(track_id)), strip(string(sequence))
    return isempty(seq) ? "track_$track" : "sequence_$(seq)_track_$track"
end

function ctc_sequence_replicate(replicate=""; sequence="")
    base, seq = strip(string(replicate)), strip(string(sequence))
    isempty(seq) && return base
    isempty(base) && return "sequence_$seq"
    return "$(base)_sequence_$seq"
end

function read_ctc_lineage(path)
    records, issues = CtcLineageRecord[], ValidationIssue[]
    for (row, raw) in enumerate(eachline(path))
        line=strip(raw)
        (isempty(line) || startswith(line,"#")) && continue
        parts=split(line)
        if length(parts)!=4
            push!(issues,ValidationIssue(row,"lineage","expected four lineage columns"))
            continue
        end
        track, start, stop, parent=parts
        first_frame, last_frame=tryparse(Int,start),tryparse(Int,stop)
        if isnothing(first_frame) || isnothing(last_frame)
            push!(issues,ValidationIssue(row,"frame","start and end frames must be integers"))
            continue
        end
        if last_frame < first_frame
            push!(issues,ValidationIssue(row,"end_frame","end frame precedes start frame"))
        end
        push!(records,CtcLineageRecord(track,first_frame,last_frame,parent))
    end
    return records,issues
end

function ctc_frame_number(row, field, index, issues)
    text = field_text(row,field)
    parsed = tryparse(Float64,strip(text))
    if isnothing(parsed) || !isfinite(parsed) || !(typemin(Int) <= big(parsed) <= typemax(Int))
        push!(issues,ValidationIssue(index,string(field),"expected integer value, got $(repr(text))"))
        return 0
    end
    # The reference parses a float first and truncates it towards zero.
    return trunc(Int,parsed)
end

function read_ctc_feature_csv(path; sequence_column="sequence", track_id_column="track_id",
                              frame_column="frame", x_column="x", y_column="y",
                              area_column="area", intensity_column="intensity")
    seq,id,t,x,y,a,f=Symbol.((sequence_column,track_id_column,frame_column,x_column,y_column,area_column,intensity_column))
    return read_table(path,"CTC feature",(id,t,x,y,a),CtcFeatureRecord) do row,index,issues
        track=required_text(row,id,"track",index,issues)
        intensity=field_number(row,f,index,issues;optional=true)
        CtcFeatureRecord(track,ctc_frame_number(row,t,index,issues),
                         field_number(row,x,index,issues),field_number(row,y,index,issues),
                         field_number(row,a,index,issues),intensity,strip(field_text(row,seq)))
    end
end

function ctc_lineage_coverage_issues(features,lineage)
    intervals=Dict(row.track_id=>row for row in lineage)
    issues=ValidationIssue[]
    for (index,feature) in enumerate(features)
        interval=get(intervals,feature.track_id,nothing)
        if isnothing(interval)
            push!(issues,ValidationIssue(index,"track_id","track is absent from lineage table"))
        elseif !(interval.start_frame <= feature.frame <= interval.end_frame)
            push!(issues,ValidationIssue(index,"frame","feature frame falls outside lineage interval"))
        end
    end
    return issues
end

function ctc_feature_signal(track,signal)
    signal=="area" && return getproperty.(track,:area)
    if signal=="intensity"
        all(row -> !isnothing(row.intensity),track) ||
            throw(ArgumentError("intensity signal requires an intensity column for every feature row"))
        return Float64[row.intensity for row in track]
    end
    distance(a,b)=sqrt((a.x-b.x)^2+(a.y-b.y)^2)
    signal=="displacement" && return [distance(row,first(track)) for row in track]
    speeds=Float64[0]
    for (previous,current) in zip(track,Iterators.drop(track,1))
        frame_delta=Base.checked_sub(current.frame,previous.frame)
        frame_delta>0 || throw(ArgumentError("speed signal requires strictly increasing frames within each track"))
        push!(speeds,distance(current,previous)/frame_delta)
    end
    return speeds
end

function ctc_features_to_trajectory_records(features; signal="speed",condition="mlci_tracking",replicate="")
    signal in CTC_FEATURE_SIGNALS || throw(ArgumentError("unknown CTC feature signal $signal"))
    groups=Dict{Tuple{String,String},Vector{CtcFeatureRecord}}()
    for feature in features
        push!(get!(() -> CtcFeatureRecord[],groups,(feature.sequence,feature.track_id)),feature)
    end
    trajectories=Observation[]
    for (sequence,track_id) in sort!(collect(keys(groups)))
        track=sort!(groups[(sequence,track_id)];by=row -> row.frame)
        values=ctc_feature_signal(track,signal)
        cell=ctc_track_cell_id(track_id;sequence)
        rep=ctc_sequence_replicate(replicate;sequence)
        for (row,value) in zip(track,values)
            push!(trajectories,Observation(condition,rep,cell,row.frame,value))
        end
    end
    return trajectories
end

function ctc_lineage_to_trajectory_records(lineage;signal="normalized_track_age",
                                            condition="mlci_tracking",replicate="",max_tracks=nothing)
    signal in CTC_LINEAGE_SIGNALS || throw(ArgumentError("unknown CTC lineage signal $signal"))
    selected=sort(lineage;by=row -> (row.start_frame,row.track_id))
    if !isnothing(max_tracks)
        max_tracks>0 || throw(ArgumentError("max_tracks must be positive when supplied"))
        selected=first(selected,min(max_tracks,length(selected)))
    end
    records=Observation[]
    for row in selected
        duration=Base.checked_sub(row.end_frame,row.start_frame)
        count=Base.checked_add(duration,1)
        for frame in row.start_frame:row.end_frame
            age=frame-row.start_frame
            value=if signal=="presence"
                1.0
            elseif signal=="track_age"
                Float64(age)
            elseif signal=="duration"
                Float64(count)
            else
                iszero(duration) ? 0.0 : age/duration
            end
            push!(records,Observation(condition,replicate,"track_$(row.track_id)",frame,value))
        end
    end
    return records
end

function write_trajectory_csv(records,path)
    rows=[(;r.cell_id,r.time,r.condition,r.signal,r.replicate) for r in records]
    if isempty(rows)
        open(io->println(io,"cell_id,time,condition,signal,replicate"),path,"w")
    else
        CSV.write(path,rows)
    end
    return path
end

# TIFF offsets are zero-based. Validate each byte span before reading.
function tiff_span(data,offset,width)
    0 <= offset <= length(data) && 0 <= width <= length(data)-offset ||
        throw(ArgumentError("TIFF field goes beyond the input"))
    return (offset+1):(offset+width)
end

function tiff_uint(data,offset,width,little)
    span=tiff_span(data,offset,width)
    order=little ? reverse(span) : span
    result=0
    for i in order
        result=(result << 8)|Int(data[i])
    end
    return result
end

"""
Read a classic single-channel, uncompressed 8- or 16-bit TIFF.
Pixels retain integer labels and row-major archive order.
"""
function read_uncompressed_grayscale_tiff(data::AbstractVector{UInt8})
    order=data[tiff_span(data,0,2)]
    little=if order==[0x49,0x49]
        true
    elseif order==[0x4d,0x4d]
        false
    else
        throw(ArgumentError("unsupported TIFF byte order"))
    end
    number(offset,width)=tiff_uint(data,offset,width,little)
    number(2,2)==42 || throw(ArgumentError("unsupported TIFF magic number"))
    ifd=number(4,4)
    entries=number(ifd,2)
    tiff_span(data,ifd+2,12*entries+4)
    number(ifd+2+12*entries,4)==0 || throw(ArgumentError("multipage TIFFs are outside the CTC reader format"))
    tags=Dict{Int,NTuple{3,Int}}()
    for index in 0:(entries-1)
        offset=ifd+2+index*12
        tags[number(offset,2)]=(number(offset+2,2),number(offset+4,4),offset+8)
    end
    function tag_values(tag,default=nothing)
        if !haskey(tags,tag)
            isnothing(default) && throw(ArgumentError("missing required TIFF tag $tag"))
            return [default]
        end
        field,count,field_offset=tags[tag]
        field_width=field==3 ? 2 : field==4 ? 4 : throw(ArgumentError("unsupported TIFF field type $field"))
        count>0 || throw(ArgumentError("empty TIFF tag $tag"))
        bytes=field_width*count
        start=bytes<=4 ? field_offset : number(field_offset,4)
        tiff_span(data,start,bytes)
        return [number(start+i*field_width,field_width) for i in 0:(count-1)]
    end
    width,height,bits=first(tag_values(256)),first(tag_values(257)),first(tag_values(258))
    first(tag_values(259,1))==1 || throw(ArgumentError("only uncompressed TIFF images are supported"))
    first(tag_values(339,1))==1 || throw(ArgumentError("only unsigned TIFF samples are supported"))
    first(tag_values(274,1))==1 || throw(ArgumentError("only top-left TIFF orientation is supported"))
    first(tag_values(277,1))==1 || throw(ArgumentError("only single-channel grayscale TIFF images are supported"))
    bits in (8,16) || throw(ArgumentError("only 8-bit and 16-bit grayscale TIFF images are supported"))
    width>0 && height>0 || throw(ArgumentError("TIFF dimensions must be positive"))
    offsets,counts=tag_values(273),tag_values(279)
    length(offsets)==length(counts) || throw(ArgumentError("TIFF strip offsets and byte counts do not match"))
    bytes_per_pixel=bits÷8
    total=Base.checked_mul(Base.checked_mul(width,height),bytes_per_pixel)
    total<=length(data) && sum(counts)==total ||
        throw(ArgumentError("TIFF pixel byte count does not match image dimensions"))
    bytes=UInt8[]
    for (offset,count) in zip(offsets,counts)
        append!(bytes,view(data,tiff_span(data,offset,count)))
    end
    pixels=[tiff_uint(bytes,i,bytes_per_pixel,little) for i in 0:bytes_per_pixel:(total-1)]
    return CtcTiffImage(width,height,bits,pixels)
end

function ctc_mask_to_feature_records(mask::CtcTiffImage;frame::Int,intensity_image=nothing,
                                     allowed_track_ids=nothing,sequence="")
    mask.width*mask.height==length(mask.pixels) || throw(ArgumentError("mask dimensions do not match its pixels"))
    if !isnothing(intensity_image)
        (intensity_image.width,intensity_image.height,length(intensity_image.pixels))==
            (mask.width,mask.height,length(mask.pixels)) ||
            throw(ArgumentError("intensity image dimensions do not match the mask"))
    end
    aggregates=Dict{Int,NTuple{4,Float64}}()
    for (i,label) in enumerate(mask.pixels)
        label==0 && continue
        !isnothing(allowed_track_ids) && !(string(label) in allowed_track_ids) && continue
        count,x,y,total=get(aggregates,label,(0.0,0.0,0.0,0.0))
        component=isnothing(intensity_image) ? 0 : intensity_image.pixels[i]
        aggregates[label]=(count+1,x+mod(i-1,mask.width),y+div(i-1,mask.width),total+component)
    end
    return map(sort!(collect(keys(aggregates)))) do label
        count,x,y,total=aggregates[label]
        intensity=isnothing(intensity_image) ? nothing : total/count
        CtcFeatureRecord(string(label),frame,x/count,y/count,count,intensity,sequence)
    end
end
