# Native replay of the finite, nine-feature classifier in the frozen rc5
# benchmark. The two random streams and split conventions are taken from the
# scikit-learn 1.8.0 and NumPy 2.3.5 reference runs (scikit-learn BSD-3-Clause).
# This implementation handles the benchmark's finite inputs and fixed tree
# parameters. It is not a general scikit-learn estimator interface.

mutable struct BenchmarkMersenne
    state::Vector{UInt32}
    next::Int
end

function BenchmarkMersenne(seed::Integer)
    state = Vector{UInt32}(undef, 624)
    state[1] = UInt32(seed)
    for i in 2:624
        previous = state[i-1]
        state[i] = UInt32(1812433253) * xor(previous, previous >> 30) + UInt32(i-1)
    end
    return BenchmarkMersenne(state, 625)
end

function forest_word!(rng::BenchmarkMersenne)
    if rng.next > 624
        for i in 1:624
            pair = (rng.state[i] & UInt32(0x80000000)) |
                   (rng.state[mod1(i+1,624)] & UInt32(0x7fffffff))
            wrap = isodd(pair) ? UInt32(0x9908b0df) : UInt32(0)
            rng.state[i] = xor(rng.state[mod1(i+397,624)], pair >> 1, wrap)
        end
        rng.next = 1
    end
    value = rng.state[rng.next]
    rng.next += 1
    value ⊻= value >> 11
    value ⊻= (value << 7) & UInt32(0x9d2c5680)
    value ⊻= (value << 15) & UInt32(0xefc60000)
    value ⊻= value >> 18
    return value
end

function forest_bounded!(rng::BenchmarkMersenne, inclusive_max::Integer)
    limit = UInt32(inclusive_max)
    iszero(limit) && return 0
    mask = typemax(UInt32) >> leading_zeros(limit)
    while true
        value = forest_word!(rng) & mask
        value <= limit && return Int(value)
    end
end


function splitter_word!(rng)
    x = iszero(rng[]) ? UInt32(1) : rng[]
    x ⊻= x << 13
    x ⊻= x >> 17
    x ⊻= x << 5
    rng[] = x
    return Int(x & UInt32(0x7fffffff))
end

function forest_class_counts(labels, weights, rows, nclasses)
    counts = zeros(Int, nclasses)
    for row in rows
        counts[labels[row]] += weights[row]
    end
    return counts
end

weighted_gini(counts) = sum(counts) * (1 - sum(abs2, counts) / sum(counts)^2)

function forest_feature_split(data, labels, weights, counts, order, dim)
    best, boundary = -Inf, -2.0
    left = zero(counts)
    for j in 1:(length(order)-1)
        row = order[j]
        left[labels[row]] += weights[row]
        a, b = data[row][dim], data[order[j+1]][dim]
        b > a + 1.0f-7 || continue
        score = -weighted_gini(left) - weighted_gini(counts .- left)
        if score > best
            best, boundary = score, Float64(a)/2 + Float64(b)/2
        end
    end
    return best, boundary
end

function forest_node_split(data, labels, weights, counts, rows, features, known_constants, inherited, rng)
    # Features constant in an ancestor remain in the prefix. This permutation
    # is shared across the left-first tree traversal.
    active = length(features)
    discovered = inherited
    sampled_constants = sampled = 0
    best, cutoff, chosen = -Inf, -2.0, -2
    while active > discovered && (sampled < 3 || sampled <= discovered - inherited + sampled_constants)
        sampled += 1
        position = sampled_constants + 1 + mod(splitter_word!(rng), active - (discovered - inherited) - sampled_constants)
        if position <= inherited
            sampled_constants += 1
            features[sampled_constants], features[position] = features[position], features[sampled_constants]
            continue
        end
        position += discovered - inherited
        dim = features[position]
        order = sort(rows; by=i -> data[i][dim])
        if data[last(order)][dim] <= data[first(order)][dim] + 1.0f-7
            discovered += 1
            features[discovered], features[position] = features[position], features[discovered]
            continue
        end
        features[active], features[position] = features[position], features[active]
        active -= 1
        score, boundary = forest_feature_split(data, labels, weights, counts, order, dim)
        if score > best
            best, cutoff, chosen = score, boundary, dim
        end
    end
    # Restore the inherited prefix for siblings and retain new constants for children.
    features[1:inherited] = known_constants[1:inherited]
    known_constants[inherited+1:discovered] = features[inherited+1:discovered]
    return chosen, cutoff, discovered
end

function fit_benchmark_tree(data, labels, draws, seed)
    weights = zeros(Int,length(data))
    for draw in draws
        weights[draw+1] += 1
    end
    rng = Ref(UInt32(forest_bounded!(BenchmarkMersenne(seed), typemax(Int32)-1)))
    features = collect(eachindex(first(data)))
    known_constants = zeros(Int,length(features))
    # Use zero-based indices and negative leaf sentinels for the reference replay.
    left, right, feature = Int[], Int[], Int[]
    threshold = Float64[]
    values = Vector{Float64}[]
    nclasses = maximum(labels)
    function add(rows, depth, inherited)
        id = length(left)+1
        counts = forest_class_counts(labels,weights,rows,nclasses)
        push!(values, counts ./ sum(counts))
        push!(left, -1)
        push!(right, -1)
        push!(feature, -2)
        push!(threshold, -2.0)
        if depth == 4 || length(rows) < 2 || count(>(0),counts) == 1
            return id
        end
        dim, split, const_features = forest_node_split(data,labels,weights,counts,rows,features,known_constants,inherited,rng)
        dim == -2 && return id
        feature[id] = dim - 1
        threshold[id] = split
        left[id] = add(filter(i->data[i][dim]<=split,rows),depth+1,const_features)-1
        right[id] = add(filter(i->data[i][dim]>split,rows),depth+1,const_features)-1
        return id
    end
    add(findall(>(0),weights),0,0)
    return (;left,right,feature,threshold,values)
end


function benchmark_tree_leaf(tree, query)
    node = 1
    while tree.left[node] != -1
        feature = tree.feature[node] + 1
        branch = query[feature] <= tree.threshold[node] ? tree.left : tree.right
        node = branch[node] + 1
    end
    return node
end

function benchmark_forest_prediction(trees, query, classes)
    leaves = [benchmark_tree_leaf(tree, query) for tree in trees]
    probabilities = zeros(length(classes))
    for (tree, leaf) in zip(trees, leaves)
        probabilities .+= tree.values[leaf]
    end
    probabilities ./= length(trees)
    return (; label=classes[argmax(probabilities)], leaves, probabilities)
end

function fit_benchmark_forest_fold(features, labels, heldout)
    length(features) == length(labels) && length(labels) >= 2 && checkbounds(Bool, labels, heldout) ||
        throw(ArgumentError("provide aligned labels, features and a valid held-out row"))
    query = Float32.(features[heldout])
    length(query) == 9 && all(isfinite, query) ||
        throw(ArgumentError("the held-out forest requires nine finite features"))
    training = filter(!=(heldout), eachindex(features))
    data = [Float32.(features[row]) for row in training]
    all(values -> length(values) == 9 && all(isfinite, values), data) ||
        throw(ArgumentError("the archived forest requires nine finite features"))
    classes = sort!(unique(labels[training]))
    encoded = [findfirst(==(label), classes)::Int for label in labels[training]]
    n = length(data)
    ensemble_rng = BenchmarkMersenne(101 + heldout)
    seeds = [forest_bounded!(ensemble_rng, typemax(Int32)-1) for _ in 1:80]
    trees = map(seeds) do seed
        bootstrap_rng = BenchmarkMersenne(seed)
        draws = [forest_bounded!(bootstrap_rng, n-1) for _ in 1:n]
        fit_benchmark_tree(data, encoded, draws, seed)
    end
    return (; classes, trees, benchmark_forest_prediction(trees, query, classes)...)
end
