using Mmap, SHA, ZipArchives
import CSV

const FRA1_ARCHIVE = "2b01658b9832a6d2a8cd4fe7f186b32d435abaae2b3c94f78dbd503936ab511e"
const FRA1_WORKBOOKS = (
    metadata=("df_tx_MCF10A.xlsx", "b7930748c5544bfe3bd8508fb15676d77f761175b4737f7056c1b4ba28cd7eee"),
    endpoint=("df_ETGs_MCF10A.xlsx", "d8f15f66f9080e09f5d9a42a83aa7a79451a61f47da828b0ac749767425ddab4"),
    erk=("df_erk_MCF10A.xlsx", "86459c2beaf6515ed32e760bdd7d1c16b4593eebea1c509b1cc0e1b603bf44e0"),
)
const FRA1_ROWS = 71459
const FRA1_FRAMES = 190
const FRA1_OUTPUT_DIGESTS = (
    "cells.tsv" => "2339a0ac120438f2e0b73fd01f9b0cbf9399b91df90e714429804133c0be5674",
    "erk.f64le" => "bc5fff3363b9bb81c8ed734a5fc0a7fd5d6307b1a67081dcf2a6af7caa8809c3",
    "reference.tsv" => "f24fb2f25bbbb6545e540af64aa5fd503f8c0c9c3eaa33d31c8743129a8e1b25",
)

function checked_zip(bytes, expected, label)
    bytes2hex(sha256(bytes)) == expected || error("Unexpected SHA-256 for $label")
    return ZipReader(bytes)
end

function open_fra1_workbook(source, entry)
    name, expected = entry
    bytes = source isa AbstractString ? open(Mmap.mmap, joinpath(source, name)) :
        zip_readentry(source, "SourceData/SupplementaryData1/$name")
    return checked_zip(bytes, expected, name)
end

function column_index(letters)
    return foldl((n, letter) -> 26 * n + (letter - 'A') + 1, letters; init=0)
end

# The byte-pinned workbooks use this flat cell grammar in sheet1.xml.
# Consume the whole row so an unrecognized cell cannot become a missing signal.
const FRA1_CELL = r"\G<c r=\"([A-Z]{1,2})([0-9]+)\"(?: s=\"[0-9]+\")?(?: t=\"([ns])\")?><v>([^<>]+)</v></c>"

function visit_fra1_cells(visit, row, expected_row, width)
    prefix = "<row r=\"$expected_row\">"
    startswith(row, prefix) || error("Unexpected worksheet row at $expected_row")
    offset = ncodeunits(prefix) + 1
    column = 0
    while offset <= ncodeunits(row)
        cell = match(FRA1_CELL, row, offset)
        isnothing(cell) && error("Unsupported worksheet cell in row $expected_row")
        letters, number, kind, value = cell.captures
        next_column = column_index(letters)
        column < next_column <= width && parse(Int, number) == expected_row ||
            error("Invalid worksheet coordinate $letters$number")
        visit(next_column, kind == "s", value)
        column = next_column
        offset += ncodeunits(cell.match)
    end
end

function visit_fra1_rows(visit, book, width)
    zip_openentry(book, "xl/worksheets/sheet1.xml") do stream
        endswith(readuntil(stream, "<sheetData>"; keep=true), "<sheetData>") ||
            error("Missing Fra-1 worksheet data")
        for index in 1:(FRA1_ROWS + 1)
            raw = readuntil(stream, "</row>"; keep=true)
            endswith(raw, "</row>") || error("Missing worksheet row $index")
            visit(index, chop(raw; tail=6), width)
        end
        startswith(read(stream, String), "</sheetData>") || error("Unexpected extra worksheet rows")
    end
end

function read_fra1_strings(book)
    xml = zip_readentry(book, "xl/sharedStrings.xml", String)
    strings = [String(m.captures[1]) for m in eachmatch(r"<si><t>([^<>&]+)</t></si>", xml)]
    unique_count = match(r" uniqueCount=\"([0-9]+)\"", xml)
    !isnothing(unique_count) && parse(Int, unique_count.captures[1]) == count("<si>", xml) == length(strings) ||
        error("Unsupported Fra-1 shared string")
    return strings
end

function decode_sheet_text(strings, shared, value)
    return shared ? strings[parse(Int, value) + 1] : String(value)
end

function read_fra1_metadata(book)
    strings = read_fra1_strings(book)
    metadata = Vector{NTuple{3,String}}(undef, FRA1_ROWS)
    fields = fill("", 3)
    visit_fra1_rows(book, 3) do index, row, width
        fill!(fields, "")
        visit_fra1_cells(row, index, width) do column, shared, value
            fields[column] = decode_sheet_text(strings, shared, value)
        end
        if index == 1
            Tuple(fields) == ("Treatment", "Well of Origin", "Replicate") ||
                error("Unexpected Fra-1 metadata headers")
        else
            all(field -> !isempty(field) && !occursin(r"[\t\r\n]", field), fields) ||
                error("Incomplete or unexpected Fra-1 metadata in row $index")
            metadata[index - 1] = Tuple(fields)
        end
    end
    return metadata
end

function finite_value(value, row)
    number = tryparse(Float64, value)
    !isnothing(number) && isfinite(number) || error("Invalid numeric worksheet value in row $row")
    return number
end

function read_fra1_endpoints(book)
    strings = read_fra1_strings(book)
    values = Vector{Union{Missing,Float64}}(missing, FRA1_ROWS)
    endpoint = 0
    visit_fra1_rows(book, 8) do index, row, width
        visit_fra1_cells(row, index, width) do column, shared, value
            if index == 1 && decode_sheet_text(strings, shared, value) == "FRA1_nuc"
                endpoint == 0 || error("Duplicate Fra-1 endpoint header")
                endpoint = column
            elseif index > 1 && column == endpoint
                shared && error("Non-numeric Fra-1 intensity in row $index")
                values[index - 1] = finite_value(value, index)
            end
        end
        index == 1 && endpoint == 0 && error("Missing FRA1_nuc endpoint header")
    end
    return values
end

function write_erk_frames(out, book)
    frame = fill(NaN, FRA1_FRAMES)
    words = similar(frame, UInt64)
    strings = read_fra1_strings(book)
    visit_fra1_rows(book, FRA1_FRAMES) do index, row, width
        if index == 1
            header = fill("", width)
            visit_fra1_cells(row, index, width) do column, shared, value
                header[column] = decode_sheet_text(strings, shared, value)
            end
            header == ["df_erk$j" for j in 1:width] || error("Unexpected EKAR frame headers")
            return
        end
        fill!(frame, NaN)
        visit_fra1_cells(row, index, width) do column, shared, value
            shared && error("Non-numeric ERK observation in row $index")
            frame[column] = finite_value(value, index)
        end
        words .= htol.(reinterpret(UInt64, frame))
        write(out, words)
    end
end

function write_fra1_reference(out, reference)
    expected = "5e165b1b4b6745065554d519201d81c195e6e016324b3609742860c7d64ef85f"
    bytes = read(reference)
    bytes2hex(sha256(bytes)) == expected || error("Unexpected SHA-256 for FRA1_WELLS.csv")
    ids = (:plate, :well, :condition, :reference)
    counts = (:paired_cells, :shortlist_size, :residence_tie_count, :residence_slots_from_tie,
              :reference_tie_count, :reference_slots_from_tie, :minimum_exchanges, :maximum_exchanges)
    values = (:difference, :difference_low, :difference_high)
    fields = (ids..., counts...)
    println(out, join((fields..., (field * "_word" for field in String.(values))...), '\t'))
    rows = CSV.File(bytes; types=String, strict=true, select=[fields...; values...])
    for row in rows
        words = map(field -> reinterpret(UInt64, parse(Float64, getproperty(row, field))), values)
        println(out, join((map(field -> getproperty(row, field), fields)..., words...), '\t'))
    end
end

function export_fra1(source, output, reference)
    output = normpath(abspath(output))
    ispath(output) && error("Fra-1 output path already exists")
    input = isdir(source) ? source : checked_zip(open(Mmap.mmap, source), FRA1_ARCHIVE, "SourceData.zip")
    mktempdir(dirname(output)) do temporary
        stage = joinpath(temporary, "fra1")
        mkdir(stage)
        open(joinpath(stage, "reference.tsv"), "w") do out
            write_fra1_reference(out, reference)
        end
        metadata = read_fra1_metadata(open_fra1_workbook(input, FRA1_WORKBOOKS.metadata))
        intensities = read_fra1_endpoints(open_fra1_workbook(input, FRA1_WORKBOOKS.endpoint))
        open(joinpath(stage, "cells.tsv"), "w") do out
            println(out, "row\tplate\twell\ttreatment\tfra1")
            for (index, ((treatment, well, plate), endpoint)) in enumerate(zip(metadata, intensities))
                println(out, join((index, plate, well, treatment, coalesce(endpoint, "")), '\t'))
            end
        end
        open(joinpath(stage, "erk.f64le"), "w") do out
            write_erk_frames(out, open_fra1_workbook(input, FRA1_WORKBOOKS.erk))
        end
        for (name, expected) in FRA1_OUTPUT_DIGESTS
            bytes2hex(open(sha256, joinpath(stage, name))) == expected ||
                error("Native Fra-1 export differs from the frozen conversion: $name")
        end
        mv(stage, output)
    end
    println("Fra-1: all three native Julia files match the frozen conversion byte for byte")
end

if abspath(PROGRAM_FILE) == @__FILE__
    length(ARGS) == 3 || error("usage: fra1-workbooks.jl SOURCEDATA_ZIP_OR_XLSX_DIR NEW_OUTPUT FRA1_WELLS_CSV")
    export_fra1(ARGS...)
end
