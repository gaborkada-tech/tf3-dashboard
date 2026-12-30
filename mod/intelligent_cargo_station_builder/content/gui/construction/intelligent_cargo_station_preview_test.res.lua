-- Temporary diagnostic hook: observe the GUI-side cursor while an ASE selector tool is hovering.
function data()
    log.message("Intelligent Cargo Station Builder: preview test resource scanned.")
    return {
        type = "react-replacement-config",
        data = {
            filePath = "intelligent_cargo_station_builder::/gui/construction/intelligent_cargo_station_preview_test.script",
            doReplaceFn = "hook",
            order = -1,
        }
    }
end
