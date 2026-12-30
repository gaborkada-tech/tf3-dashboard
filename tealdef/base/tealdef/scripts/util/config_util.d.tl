recordDef = true

global record ConfigUtil
	changeScriptConfig : function<T>(configRes : ResName, fn : function(config : T))
end

recordDef = false
