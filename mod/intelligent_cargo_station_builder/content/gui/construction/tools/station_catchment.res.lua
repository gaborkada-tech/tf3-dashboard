-- Read-only station catchment diagnostic selector.
function data()
    return {
        type = "construction_tool",
        data = {
            getDefinitionFn = {
                fileName = "intelligent_cargo_station_builder::/gui/construction/tools/station_catchment.script@getDefinition_catchment",
            },
        },
    }
end
