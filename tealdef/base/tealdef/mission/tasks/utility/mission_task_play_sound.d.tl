recordDef = true

global record MissionTaskPlaySound is MissionInterface.TaskScript<MissionTaskPlaySound.State, MissionTaskPlaySound.Params>
	record Params
		file : FilePath
	end
	record State
	end
end

recordDef = false
