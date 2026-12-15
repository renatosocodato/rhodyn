# The archived reporters use exact decimal observation grids rather than
# a tolerance on nearby binary64 values.
function archive_units(text, scale::Integer)
    parts = match(r"\A([+-]?)([0-9]+)(?:\.([0-9]+))?(?:[eE]([+-]?[0-9]+))?\z", text)
    isnothing(parts) && error("Expected an archived decimal value: $text")
    sign, whole, fraction, power = parts.captures
    places = something(fraction, "")
    exponent = parse(Int, something(power, "0")) - length(places)
    value = scale * parse(BigInt, whole * places)
    if exponent < 0
        value, remainder = divrem(value, big(10)^(-exponent))
        iszero(remainder) || error("Value does not fit the archived grid: $text")
    else
        value *= big(10)^exponent
    end
    return sign == "-" ? -value : value
end
