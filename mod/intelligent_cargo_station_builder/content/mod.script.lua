-- Keep the mod's declared runScript entry point without the removed mouse-position diagnostics.
function data()
    return {
        runFn = function(captureParams, settings, allModParams)
        end,
    }
end
