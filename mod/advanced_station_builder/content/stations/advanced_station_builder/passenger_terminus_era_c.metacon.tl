-- Menu entry: passenger terminus of era C (see menu.lua).
local menu = ug_require "advanced_station_builder::/stations/advanced_station_builder/menu.lua" as {string : function(string) : MetaConstructionDesc}

return menu["passengerTerminus"]("c")
