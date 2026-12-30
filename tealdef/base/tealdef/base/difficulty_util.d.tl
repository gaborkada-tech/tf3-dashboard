recordDef = true

global enum GameDifficulty
	"Easy"
	"Medium"
	"Hard"
	"VeryHard"
end

global record DifficultyUtil
	calculateDifficulty : function(modParams : {string : integer}) : GameDifficulty
	getModParamPreset : function(difficulty : GameDifficulty) : {string:integer}
	getLabel : function(difficulty : GameDifficulty) : string
	getScale : function(modParam : string, level : integer) : number
	getAllValues : function(modParam : string) : {number}
end

recordDef = false
