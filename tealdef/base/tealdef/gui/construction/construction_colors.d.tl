recordDef = true

global record ConstructionColors
	record ModifierColor
		Valid : GResColor
		Invalid : GResColor
		Upgrade : GResColor
		Downgrade : GResColor
		InProgress : GResColor
	end
	Modifier : ModifierColor

	Bulldozer : GResColor
end

recordDef = false
