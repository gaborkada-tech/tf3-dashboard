recordDef = true

global record StringUtil 
	format: function(string) : string 
	format: function(string, {string : string}) : string 
	format: function(string, {string : string}) : string 
	format: function(string, string, ...: any) : string

	starts: function(string, string) : boolean
	ends: function(string, string): boolean
end

recordDef = false
