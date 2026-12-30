recordDef = true

global record ModUtil
	record ToAddModResult
		dependent : string
		name : string
		loadBefore : boolean
		optional : boolean
	end

	record MissingModResult
		enum Reason
			"NotFound"
			"IncorrectVersion"
		end
		dependent : string
		reason : Reason
		name : string
		loadBefore : boolean
		optional : boolean
		displayName : string
		url : string
	end

	record ModOrderResult
		dependent : string
		name : string
	end

	record ModIncompatibilityResult
		incompatible : string
		name : string
	end

	record ModNameAndVersion
		name : string
		version : integer
	end

	validateActiveMods : function(activeMods : {string}, onlyMods? : {string}) 
		: {ModUtil.ToAddModResult}, {ModUtil.MissingModResult}, {ModUtil.ModOrderResult}, {ModUtil.ModIncompatibilityResult}

	validateMod : function(modDesc : Mod.ModDesc, order : integer, modName : string, modOrder : {string : integer}, 
		toAdd : {ModUtil.ToAddModResult}, missing : {ModUtil.MissingModResult}, 
		incorrectOrder :  {ModUtil.ModOrderResult}, incompatible : {ModUtil.ModIncompatibilityResult})


	getProblemDescription : function(toAdd : {ModUtil.ToAddModResult}, missing : {ModUtil.MissingModResult}, 
		incorrectOrder : {ModUtil.ModOrderResult}, incompatible : {ModUtil.ModIncompatibilityResult}) 
		: string, boolean
end


recordDef = false
