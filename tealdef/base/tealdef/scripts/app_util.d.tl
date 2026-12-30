recordDef = true

global record AppUtil
	isGamepadInputMode : function() : boolean
	getMouseOrGamepad : function<MouseType, GamepadTypeT>(mouse : MouseType, gamepad : GamepadTypeT) : MouseType|GamepadTypeT
end

recordDef = false
