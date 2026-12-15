using Test
include(joinpath(@__DIR__, "../bin/fra1-workbooks.jl"))

function worksheet_row(text)
    observations = fill(NaN, 190)
    visit_fra1_cells(text, 7, 190) do column, shared, value
        @test !shared
        observations[column] = finite_value(value, 7)
    end
    return observations
end

@testset "Fra-1 worksheet row coordinates" begin
    row = worksheet_row("<row r=\"7\"><c r=\"AM7\"><v>1.25</v></c><c r=\"GH7\"><v>2.5</v></c>")
    @test findall(isfinite, row) == [39, 190]
    @test row[[39, 190]] == [1.25, 2.5]
    @test all(isnan, worksheet_row("<row r=\"7\">"))
    @test_throws ErrorException finite_value("NaN", 7)
    @test_throws ErrorException finite_value("1e999", 7)
    @test_throws ErrorException worksheet_row("<row r=\"7\"><c r=\"AM8\"><v>3</v></c>")
    @test_throws ErrorException worksheet_row("<row r=\"7\"><c r=\"GI7\"><v>3</v></c>")
    @test_throws ErrorException worksheet_row("<row r=\"7\"><c r=\"A7\"/><c r=\"B7\"><v>3</v></c>")
    @test_throws ErrorException worksheet_row("<row r=\"7\"><c r=\"B7\"><v>3</v></c><c r=\"B7\"><v>4</v></c>")
    @test_throws ErrorException worksheet_row("<row r=\"7\"><c r=\"B7\"><v>3</v></c><c r=\"A7\"><v>4</v></c>")
end
