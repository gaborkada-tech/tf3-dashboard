recordDef = true

global record CompanySFX
	Unlock : {FilePath}
	LevelUp : {FilePath}
	
	record AnimationSFX
		VeryLow : {FilePath}
		Low : {FilePath}
		Medium : {FilePath}
		High : {FilePath}
		VeryHigh : {FilePath}
	end
	Animation : AnimationSFX
end

recordDef = false
