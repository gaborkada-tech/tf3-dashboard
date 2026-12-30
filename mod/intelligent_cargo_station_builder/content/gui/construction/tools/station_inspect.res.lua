-- Diagnostic selector for an already-built modular cargo station.
function data()
    return {
        type = "construction_tool",
        data = {
            getDefinitionFn = {
                fileName = "intelligent_cargo_station_builder::/gui/construction/tools/station_inspect.script@getDefinition_inspect",
            },
        },
    }
end
