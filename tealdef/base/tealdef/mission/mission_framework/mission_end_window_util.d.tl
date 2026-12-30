recordDef = true

global record MissionEndWindowUtil
	record MissionEndWindowContentParam
		stars : {string : boolean}
		medals : {string : boolean}
		success : boolean
		isTutorial : boolean
		onClose : function(?boolean)
	end

	MissionEndWindowContent : Recipe<MissionEndWindowContentParam>
end


recordDef = false
