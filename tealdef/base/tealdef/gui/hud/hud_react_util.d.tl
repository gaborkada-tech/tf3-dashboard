recordDef = true

global record HudReactUtil
	DefaultVisDistDetailThreshold : number
	DefaultCameraHeightThreshold : number
	DefaultCameraHeightLowerCutoff : number
	DefaultHudLodFarRangeThreshold : number

	-- convert the config formulated with lua tables into the actual userdata type
	makeVisibilityThresholdsUserdata : function(visibilityThresholds : Builtin.Type.VisibilityThresholds) : Builtin.Type.VisibilityThresholds

	makeDefaultVisibilityThresholds : function() : Builtin.Type.VisibilityThresholds

	findSubEntityThresholds : function(
		thresholds : Builtin.Type.VisibilityThresholds,
		detailsType : api.gui.SelectionDetails.Type,
		makeIfNotExisting? : boolean
	) : Builtin.Type.VisibilityThresholds.OfSubEntity
	setSubEntityThresholds : function(
		thresholds : Builtin.Type.VisibilityThresholds,
		detailsType : api.gui.SelectionDetails.Type,
		value : Builtin.Type.VisibilityThresholds.OfSubEntity
	) : Builtin.Type.VisibilityThresholds
	resetSubEntityThresholds : function(
		thresholds : Builtin.Type.VisibilityThresholds,
		detailsType : api.gui.SelectionDetails.Type
	) : Builtin.Type.VisibilityThresholds

	setMainIconsLayer : function(
		thresholds : Builtin.Type.VisibilityThresholds,
		componentType : Engine.ComponentType,
		layer : integer
	) : Builtin.Type.VisibilityThresholds
	setSubAndMainIconsLayer : function(
		thresholds : Builtin.Type.VisibilityThresholds,
		componentType : Engine.ComponentType,
		detailsType : api.gui.SelectionDetails.Type,
		layer : integer
	) : Builtin.Type.VisibilityThresholds

	findComponentEntityThresholds : function(
		thresholds : Builtin.Type.VisibilityThresholds,
		type : api.engine.ComponentType,
		makeIfNotExisting? : boolean
	) : Builtin.Type.VisibilityThresholds.OfComponent
	setComponentEntityThresholds : function(
		thresholds : Builtin.Type.VisibilityThresholds,
		type : api.engine.ComponentType,
		value : Builtin.Type.VisibilityThresholds.OfComponent
	) : Builtin.Type.VisibilityThresholds

	record LineViewerSnapFactors
		view : number
		world : number
	end
	makeDefaultLineViewerSnapFactors : function() : LineViewerSnapFactors

	makeVehicleIconOffsets : function(vehicleIconOffsets : {string : {number}}) : {Carrier : Vec3f}
end

recordDef = false
