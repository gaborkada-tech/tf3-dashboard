recordDef = true

global record DefaultColors
	-- basic colors
	Invisible : GResColor

	NeutralDarkest : GResColor
	NeutralVeryDark : GResColor
	NeutralDark : GResColor
	NeutralMedium : GResColor
	NeutralLight : GResColor
	NeutralVeryLight : GResColor
	NeutralLightest : GResColor

	-- theme
	BaseVeryDark : GResColor
	BaseDark : GResColor
	BaseDarkMedium : GResColor
	BaseMedium : GResColor
	BaseLightMedium : GResColor
	BaseLight : GResColor
	BaseVeryLight : GResColor

	AccentVeryDark : GResColor
	AccentDark : GResColor
	AccentMedium : GResColor
	AccentLight : GResColor
	AccentVeryLight : GResColor

	-- (very base) game related colors
	Ok : GResColor
	Warning : GResColor
	Error : GResColor
	Info : GResColor

	Highlight : GResColor

	Positive : GResColor
	Negative : GResColor
	Indifferent : GResColor

	record DebugColors
		Quirky : GResColor
		Furious : GResColor
		Easy : GResColor
		Cynic : GResColor
		Hopeful : GResColor
	end
	Debug : DebugColors
end

recordDef = false
