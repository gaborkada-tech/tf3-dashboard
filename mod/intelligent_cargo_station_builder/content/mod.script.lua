-- Non-invasive bootstrap. Construction integration is intentionally kept out
-- of the first analysis-core revision.
local logged = false

function data()
    return {
        runFn = function()
            if not logged then
                logged = true
                print("Intelligent Cargo Station Builder: analysis core loaded (revision 1).")
            end
        end,
    }
end
