local translate = _
local ssu = require "::/gui/main/stylesheetutil.lua"
function data()
    local result = {}
    local add = ssu.makeAdder(result)
    -- This game's selectors use Element!class, rather than web CSS .class.
    add("BoxLayout!marangg-cargo-range-panel", { outerSpacing = {16, 12}, innerSpacing = {8, 10} })
    add("Slider!marangg-cargo-range-slider", { size = {440, 28} })
    add("BoxLayout!marangg-cargo-range-panel!marangg-cargo-range-compact", {
        outerSpacing = {0, 4}, innerSpacing = {4, 4},
    })
    add("Slider!marangg-cargo-range-slider!marangg-cargo-range-compact", { size = {300, 28} })
    -- Remove button padding so both gaps around the slider use the same spacing.
    add("Button!marangg-cargo-range-action", { padding = {0, 0, 0, 0}, outerSpacing = {0, 0}, minSize = {0, 0} })
    -- Flow needs a bounded width to put long translated actions on a new row.
    add("FlowLayout!marangg-cargo-range-actions", { size = {300, -1}, maxSize = {300, -1}, innerSpacing = {16, 8}, outerSpacing = {0, 0} })
    -- Supply the native hint catalogue on the control's focus/hover path too.
    -- Use the same sort keys as ConstructionAction to merge, not duplicate, hints.
    -- The recipe owns useInputAction handlers. Its child layout/slider does
    -- not own them; register prompts on that recipe as well as its children.
    add("BoxLayout!marangg-cargo-range-panel, Slider!marangg-cargo-range-slider, Button!marangg-cargo-range-action, R::CargoRangeInlineControls!marangg-cargo-range-shortcut-owner", {
        actionPromptList = {
            { ia = "constructOpt5", text = translate("Cargo range"), sortKey = "action-constructionbuilder-5a" },
            { ia = "constructOpt6", text = translate("Cargo range"), sortKey = "action-constructionbuilder-5b" },
        },
    })
    -- The same recipe handles both scopes. Keep the working native hint owner
    -- and override its label only on passenger controls.
    add("BoxLayout!marangg-cargo-range-panel!marangg-passenger-range, Slider!marangg-cargo-range-slider!marangg-passenger-range, Button!marangg-cargo-range-action!marangg-passenger-range, R::CargoRangeInlineControls!marangg-cargo-range-shortcut-owner!marangg-passenger-range", {
        actionPromptList = {
            { ia = "constructOpt5", text = translate("Passenger range"), sortKey = "action-constructionbuilder-5a" },
            { ia = "constructOpt6", text = translate("Passenger range"), sortKey = "action-constructionbuilder-5b" },
        },
    })
    add("BoxLayout!marangg-cargo-range-panel!marangg-maintenance-range, Slider!marangg-cargo-range-slider!marangg-maintenance-range, Button!marangg-cargo-range-action!marangg-maintenance-range, R::CargoRangeInlineControls!marangg-cargo-range-shortcut-owner!marangg-maintenance-range", {
        actionPromptList = {
            {ia="constructOpt5", text=translate("Maintenance range"), sortKey="action-constructionbuilder-5a"},
            {ia="constructOpt6", text=translate("Maintenance range"), sortKey="action-constructionbuilder-5b"},
        },
    })
    -- Airport hangars have a second slider. It must not claim the catchment shortcuts.
    add("BoxLayout!marangg-cargo-range-panel!marangg-maintenance-range-no-shortcuts, Slider!marangg-cargo-range-slider!marangg-maintenance-range-no-shortcuts, Button!marangg-cargo-range-action!marangg-maintenance-range-no-shortcuts, R::CargoRangeInlineControls!marangg-cargo-range-shortcut-owner!marangg-maintenance-range-no-shortcuts", {actionPromptList={}})
    add("Component!marangg-cargo-range-confirmation", {
        backgroundColor = {0.09, 0.12, 0.15, 0.96},
        borderColor = {0.28, 0.42, 0.53, 1}, borderWidth = {1, 1, 1, 1},
        padding = {12, 12, 12, 12}, outerSpacing = {0, 8},
    })
    add("BoxLayout!marangg-cargo-range-confirm-content", { innerSpacing = {0, 12}, outerSpacing = {0, 0} })
    add("TextView!marangg-cargo-range-confirm-title", { fontSize = 18, color = {0.92, 0.96, 1, 1} })
    add("Button!marangg-cargo-range-confirm-button", { minSize = {90, 24}, padding = {8, 4, 8, 4} })
    add("BoxLayout!marangg-cargo-station-editor", { innerSpacing = {0, 8}, outerSpacing = {0, 4} })
    add("BoxLayout!marangg-cargo-range-panel TextView", { textAutoWrap = true, maxSize = {440, -1} })
    add("BoxLayout!marangg-cargo-range-panel!marangg-cargo-range-compact TextView", { textAutoWrap = true, maxSize = {300, -1} })
    add("Button!marangg-cargo-range-action TextView", { textAutoWrap = true, maxSize = {300, -1} })
    add("BoxLayout!marangg-cargo-range-panel!marangg-cargo-range-compact Component!marangg-cargo-range-confirmation TextView", { textAutoWrap = true, maxSize = {276, -1} })
    add("Component!marangg-cargo-range-confirmation FlowLayout!marangg-cargo-range-actions", { size = {276, -1}, maxSize = {276, -1} })
    add("BoxLayout!marangg-cargo-range-panel!marangg-cargo-range-compact Component!marangg-cargo-range-confirmation Button!marangg-cargo-range-confirm-button TextView", { textAutoWrap = true, maxSize = {260, -1} })
    -- The checkbox has its own icon and padding inside the same 300px column.
    add("BoxLayout!marangg-cargo-range-panel!marangg-cargo-range-compact CheckBox TextView, BoxLayout!marangg-cargo-range-mixed CheckBox TextView", { textAutoWrap = true, maxSize = {260, -1}, textAlignment = {0, 0.5} })
    add("BoxLayout!marangg-cargo-range-mixed", { size = {300, -1}, maxSize = {300, -1} })
    -- Station/depot cards already inherit the native card's width constraint.
    -- Only enable wrapping here; do not widen its scroll container.
    add("BoxLayout!marangg-cargo-station-editor TextView", { textAutoWrap = true })
    return result
end
