recordDef = true

global record MissionTaskJoin is MissionInterface.TaskScript<MissionTaskJoin.State, MissionTaskJoin.Params>
	record Params
		taskKeys : {string}
		showProgress : boolean
	end
	record State
		waitingForTaskKeys : {string : boolean}
	end
end

recordDef = false
