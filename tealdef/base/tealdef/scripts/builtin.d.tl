recordDef = true

global record Builtin
	record Type
		record Orientation
			Horizontal : Orientation
			Vertical : Orientation
		end

		record TabOrientation
			North : TabOrientation
			South : TabOrientation
			East : TabOrientation
			West : TabOrientation
		end

		record ImageViewScaling
			AutoFit : ImageViewScaling
			AutoZoom : ImageViewScaling
			Stretch : ImageViewScaling
		end

		record ScrollBarPolicy
			AlwaysOff : ScrollBarPolicy
			AlwaysOn : ScrollBarPolicy
			AsNeededButAlwaysReserveSpace : ScrollBarPolicy
			AsNeeded : ScrollBarPolicy
			Simple : ScrollBarPolicy
		end

		record ListBehavior
			Default : ListBehavior
			AutoDeselectDisabledItems : ListBehavior
			Navigational : ListBehavior
		end

		record ToolTipPosition
			Cursor : ToolTipPosition
			Left : ToolTipPosition
			Right : ToolTipPosition
			Below : ToolTipPosition
			Above : ToolTipPosition
			Center : ToolTipPosition
		end

		record EdgeRenderable
			record Edge
				userdata

				new : function(EdgeGeometry): Edge
				geometry : EdgeGeometry
				colors : {Vec4f}
				width : number
				offsetZ : number
				stepSize : number
			end
		end

		record MissionArrowRenderable
			record Arrow
				userdata

				new : function(): Arrow
				entity : Engine.Entity
				position : Vec3f
				scaling : number
				color : Vec4f
			end
		end

		record ConstructionAction
			--- Construction builder action descriptor.
			record ConstructionBuilder
				userdata
				new : function() : ConstructionBuilder

				--- Resource names of the constructions
				constructions : {ResName}
				--- Construction template (-1 for no template)
				constructionTemplate : integer
				--- Parameters of the construction
				params : table
				height : number
				rotation : number
				rotationY : number
				rotationX : number
				--- Randomize option for assets
				assetRandomize : boolean
				--- Set audio played when building
				builderAudioRes : {ResName}
				--- Set rotation change function
				onRotationChangeFn : function(newRotation : number)
			end

			--- Edge builder action descriptor.
			record StreetEdgeBuilder
				userdata
				new : function() : StreetEdgeBuilder

				--- Resource name of the street
				resName : ResName
				--- Bus lane option
				busLane : boolean
				--- Tram track type option
				tramTrackType : TramTrackType
				--- Player owned option
				playerOwned : boolean
				--- Curved option
				curved : boolean
				--- Align to terrain option
				alignToTerrain : number
				--- Enable snapping option
				enableSnapping : boolean
				--- Level option
				level : number
				--- Height option
				height : number
				--- Slope option
				slope : number | nil
				--- Bridge type ID
				bridgeTypeId : integer
				--- Tunnel type ID
				tunnelTypeId : integer
				--- Railroad crossing type ID
				railroadCrossingTypeId : integer
				--- Enable underground mode option
				undergroundMode : boolean
				--- Set align to terrain function
				onClearFn : function()
				--- Set slope fixed
				onFixSlopeToggledFn : function(enabled : boolean)
				--- Set height change function
				onHeightChangeFn : function(newHeight : number)
				--- Set follow terrain enabled function
				onFollowTerrainEnabledFn : function(enabled : boolean)
				bridgeHeight : number
				bridgeMinHeight : number
				tunnelHeight : number
				tunnelMinHeight : number
				builderAudioRes : ResName
			end

			record ModifierColor
				userdata
				new : function() : ModifierColor

				validSubtle : Vec4f
				validIntense : Vec4f
				invalidSubtle : Vec4f
				invalidIntense : Vec4f
				upgrade : Vec4f
				downgrade : Vec4f
				inProgress : Vec4f
			end

			--- Edge and node modifier action descriptor.
			record StreetEdgeNodeModifier
				userdata
				new : function() : StreetEdgeNodeModifier

				--- Resource name of the street
				resName : ResName
				--- Bus lane option
				busLane : boolean
				--- Tram track type option
				tramTrackType : TramTrackType
				--- Player owned option
				playerOwned : boolean
				--- Prevent towns from updating or extending this road
				roadDevelopmentLocked : boolean
				--- Make player owned when changing something
				makePlayerOwnedOnChange : boolean
				--- Symmetric lanes option
				symmetricLanes : boolean
				--- Traffic lights option
				trafficLights : boolean
				--- Override lane configs option
				overrideLaneConfigs : boolean
				--- Override edge decoration options
				overrideEdgeDecorations : boolean
				--- Set underground mode
				undergroundMode : boolean
				--- Set color
				color : ModifierColor
				--- Set audio played when building
				builderAudioRes : ResName
			end

			--- Track edge builder action descriptor.
			record TrackEdgeBuilder
				userdata
				new : function() : TrackEdgeBuilder

				--- Resource name of the track
				resName : ResName
				catenary : boolean
				--- Align to terrain option
				alignToTerrain : number
				--- Enable snapping option
				enableSnapping : boolean
				--- Level option
				level : number
				--- Height option
				height : number
				--- Slope option
				slope : number | nil
				--- Bridge type ID
				bridgeTypeId : integer
				--- Tunnel type ID
				tunnelTypeId : integer
				--- Railroad crossing type ID
				railroadCrossingTypeId : integer
				--- Set underground mode
				undergroundMode : boolean
				--- Set align to terrain function
				onClearFn : function()
				--- Set slope fixed
				onFixSlopeToggledFn : function(enabled : boolean)
				--- Set height change function
				onHeightChangeFn : function(newHeight : number)
				--- Set follow terrain enabled function
				onFollowTerrainEnabledFn : function(enabled : boolean)
				bridgeHeight : number
				bridgeMinHeight : number
				tunnelHeight : number
				tunnelMinHeight : number
				builderAudioRes : ResName
			end

			--- Track edge modifier action descriptor.
			record TrackEdgeModifier
				userdata
				new : function() : TrackEdgeModifier

				--- Resource name of the track
				resName : ResName
				--- Resource name of the track to revert to
				resNameRevert : ResName
				--- Catenary option
				catenary : boolean
				--- High speed option
				highSpeed : boolean
				--- Edge decoration option
				edgeDecoration : integer
				--- Override lane configs option
				overrideLaneConfigs : boolean
				--- Override edge decoration options
				overrideEdgeDecorations : boolean
				--- Set underground mode
				undergroundMode : boolean
				--- Set color
				color : ModifierColor
				--- Set audio played when building
				builderAudioRes : ResName
			end

			--- Street terminal builder action descriptor.
			record EdgeObjectBuilder
				userdata
				new : function() : EdgeObjectBuilder

				--- Resource name of the terminal
				resName : ResName
				params : table
				--- One way choice
				oneWay : boolean
				--- Enable underground mode
				undergroundMode : boolean
				builderAudioRes : ResName
			end

			--- Lane modifier action descriptor.
			record LaneModifier
				userdata
				new : function() : LaneModifier

				color : ModifierColor
				lineColors : {Vec3f}
				tramMode : boolean
				--- Set underground mode
				undergroundMode : boolean
				builderAudioRes : ResName
			end

			--- Crosswalk modifier action descriptor.
			record CrosswalkModifier
				userdata
				new : function() : CrosswalkModifier

				color : ModifierColor
				--- Set underground mode
				undergroundMode : boolean
				builderAudioRes : ResName
			end

			--- Brush parameters action descriptor.
			record BrushParams
				userdata
				new : function() : BrushParams

				--- Radius of the brush
				radius : number
				--- Index of the brush
				brushIndex : integer
				--- Opacity/strength of the brush
				opacity : number
				--- Rotation of the brush
				rotation : number
				--- Material of the brush
				material : number
			end

			--- Terrain modifier action descriptor.
			record TerrainModifier
				userdata
				new : function() : TerrainModifier

				--- Terrain modifier mode
				record Mode
					Raise : Mode
					Lower : Mode
					Smooth : Mode
					Flatten : Mode
					Textured : Mode
				end

				--- Mode of the terrain modifier
				mode : Mode
				--- Brush parameters
				brushParams : ConstructionAction.BrushParams
				--- Invert option
				invert : boolean
				--- Height map file path
				heightMap : string
				builderAudioRes : ResName
			end

			--- Terrain painter action descriptor.
			record TerrainPainter
				userdata
				new : function() : TerrainPainter

				--- Brush parameters
				brushParams : ConstructionAction.BrushParams
				--- Slope of the brush
				slope : number
				--- Invert slope option
				slopeInvert : boolean
				builderAudioRes : ResName
			end

			--- Asset brush action descriptor.
			record AssetBrush
				userdata
				new : function() : AssetBrush

				--- Brush parameters
				brushParams : ConstructionAction.BrushParams
				--- Skip collision option
				ignoreCollision : boolean
				--- List of asset resource names
				assets : {ResName}
				--- Slope of the brush
				slope : number
				--- Invert slope option
				slopeInvert : boolean
				--- Random rotation option
				randomRotation : boolean
				--- When no assets are provided, this flag signals if assets should be erased instead
				eraseWhenEmpty : boolean
				builderAudioRes : ResName
			end

			--- Town builder action descriptor.
			record TownBuilder
				userdata
				new : function() : TownBuilder

				--- Initial land use capacity
				initialLandUseCapacity : {integer, integer, integer}
				--- Land use to cargo needs mapping
				landUse2CargoNeeds : {{CargoTypeId | nil}, {CargoTypeId | nil}, {CargoTypeId | nil}}
				--- Initial major street angle range
				initialMajorStreetAngleRange : number
				capacityScalingFactor : number
				builderAudioRes : ResName
			end

			--- Bulldozer action descriptor.
			record Bulldozer
				userdata
				new : function() : Bulldozer

				--- Set to bulldozer underground mode
				undergroundMode : boolean

				--- Circle border color for bulldozer action
				circleBorderColor : Vec4f
				--- Circle fill color for bulldozer action
				circleFillColor : Vec4f
				--- Circle border width for bulldozer action
				circleBorderWidth : number
				--- Circle animation easing for bulldozer action
				circleAnimEasing : Easing
				--- Circle animation duration for bulldozer action
				circleAnimDuration : number
				--- Crosshair color for bulldozer action
				crosshairColor : Vec4f
				builderAudioResFallback : ResName
			end

			--- Module builder action descriptor.
			record ModuleBuilder
				userdata
				new : function() : ModuleBuilder

				--- Construction entity
				constructionEntity : Engine.Entity
				--- Module resource name
				moduleResName : ResName
				builderAudioRes : ResName
			end

			--- Module bulldozer action descriptor.
			record ModuleBulldozer
				userdata
				new : function() : ModuleBulldozer

				--- Construction entity
				constructionEntity : Engine.Entity
				builderAudioResFallback : ResName
			end
		end

		record ControlPointInfo
			userdata

			record State
				Invalid : State
				Normal : State
				Hover : State
				Dragging : State
				Idle : State
				IdleOverEdge : State
			end

			new : function(Vec3f, number, number, State) : ControlPointInfo
			position : Vec3f
			offsetZ : number
			radius : number
			state : State
		end
		
		record FloatingLayoutOverflowMode
			None : FloatingLayoutOverflowMode
			Overflow : FloatingLayoutOverflowMode -- this mode will ignore outerSpacing, borderWidth, padding but allow leaving the parent rect
			KeepInside : FloatingLayoutOverflowMode
		end

		record InputActionBubbleUpFilter
			allowAll : function() : InputActionBubbleUpFilter
			allowOnly : function(inputActionIds : {string}) : InputActionBubbleUpFilter
			filterOutAll : function() : InputActionBubbleUpFilter
			filterOut : function(inputActionIds : {string}) : InputActionBubbleUpFilter
		end

		record LineVisualization
			new : function() : LineVisualization

			entity : Engine.Entity
			transparency : number
		end

		record VisibilityThresholds
			new : function() : VisibilityThresholds

			record OfComponent
				new : function() : OfComponent

				--- Forces the hud icon to always be visible
				forceVisible : boolean
				--- Minimum camera distance from which the hud icon gets drawn
				minDist : number
				--- Scale multiplier for hud icon
				scale : number
				--- Whether this component visibility scale is impacted by graphics settings
				ignoreIconDistanceSettings : boolean
				--- Maximum camera distance until which the hud icon gets drawn
				maxDist : number
				--- add random value to add to MaxDist
				randomizeMaxDistBase : number
				--- Controls the draw order of the main hud icon (lower toward front)
				layer : integer
				--- Controls hud icon physics impact, 0 is disabled, 1 is light, >= 2 is heavy
				physicsImpact : integer
			end
			record OfSubEntity
				new : function() : OfSubEntity

				--- when exceeding this camera distance, the main icon is shown instead of sub icons, when set to negative number, sub icons are never shown, when set to nil, both parent icon and sub entity icons are shown
				detailsThreshold : number
				--- Controls the draw order of the subentity hud icon (lower toward front)
				layer : integer
				--- Controls hud icon physics impact, 0 is disabled, 1 is light, >= 2 is heavy
				physicsImpact : integer
			end

			cameraHeightThreshold : number
			cameraHeightLowerCutoff : number
			hudLodFarRangeThreshold : number
			forComponents : {{Engine.ComponentType, OfComponent}}
			forSubEntities : {{Gui.SelectionDetails.Type, OfSubEntity}}
		end
		
		--- one emitter in a particle systen
		record ParticleSystem2dEmitter
			new : function() : ParticleSystem2dEmitter

			--- whether or not this emitter should currently emit
			--- ignored for sub-emitters with enableAtBirth or enableAtDeath set to true
			emissionEnabled : boolean

			--- allow to slowdown or speed up the emission rate
			speed : number

			--- if > 0, particle system will stop after duration
			--- if -1 and this is a sub-emitter, it will stop when the parent particle dies, otherwise it will never stop
			duration : ParticleParamFloat
			
			--- texture of the particle
			texture : string

			--- spawn rate
			emissionInterval : ParticleParamFloat

			--- if >= 0, limits spawned particles per burst (-1 = unlimited)
			burstCount : ParticleParamFloat

			--- wait time between bursts (only used when burstCount >= 0)
			burstInterval : ParticleParamFloat

			--- lifetime of each particle
			lifeTime : ParticleParamFloat

			--- list of sub-emitters started from this emitter's particles
			subEmitters : {ParticleSystem2dSubEmitter}

			--- emitter shape (ContentRect or Circle)
			shape : ParticleSystem2dEmitterShape

			--- initial velocity
			velocity : ParticleParamVec2f

			--- velocity component along emission direction
			velocityByDirection : ParticleParamFloat

			--- additional velocity curve over the lifetime of the particles (added to base velocity)
			velocityOverLifeTime : ParticleParamCurveVec2f

			--- gravity applied to the particles (added to velocity every frame)
			gravity : ParticleParamVec2f

			--- reference orientation vector for rotation calculations (default: {0, -1})
			--- if 0, 0 and this is a sub-emitter, orientation will be inhertted from parent particle current veloctiy
			orientation : Vec2f

			--- rotation component along emission direction (multiplier for direction angle in degrees)
			rotationByDirection : ParticleParamFloat

			--- initial rotation of the particles
			rotation : ParticleParamFloat

			--- rotation speed of the particles (added to rotation every frame)
			rotationSpeed : ParticleParamFloat

			--- rotation speed component along emission direction (multiplier for direction angle in degrees)
			rotationSpeedByDirection : ParticleParamFloat

			--- color curve over the lifetime of the particles (RGB)
			colorOverLifeTime : ParticleParamCurveVec3f

			--- alpha curve over the lifetime of the particles (A)
			alphaOverLifeTime : ParticleParamCurveFloat

			--- initial size of a particle
			size : ParticleParamVec2f

			--- size curve over the lifetime of the particles (XY)
			scaleOverLifeTime : ParticleParamCurveVec2f
		end

		record ParticleSystem2dSubEmitter
			new : function() : ParticleSystem2dSubEmitter
			new : function(emitterIndex : integer, enableAtBirth? : boolean, enableAtDeath? : boolean) : ParticleSystem2dSubEmitter

			--- index into ParticleSystem2d.emitters
			emitterIndex : integer

			--- starts sub-emitter when parent particle is born
			enableAtBirth : boolean

			--- starts sub-emitter when parent particle dies
			enableAtDeath : boolean
		end


		interface ParticleSystem2dEmitterShape
			--- marker interface for emitter shapes
		end

		record ParticleSystem2dEmitterShapeContentRect is ParticleSystem2dEmitterShape
			new : function() : ParticleSystem2dEmitterShapeContentRect
			new : function(pos01 : Vec2f) : ParticleSystem2dEmitterShapeContentRect
			pos01 : ParticleParamVec2f
		end

		record ParticleSystem2dEmitterShapeCircle is ParticleSystem2dEmitterShape
			new : function() : ParticleSystem2dEmitterShapeCircle
			new : function(minRadius : number, maxRadius : number, minAngle? : number, maxAngle? : number) : ParticleSystem2dEmitterShapeCircle
			minRadius : number
			maxRadius : number
			minAngle : number
			maxAngle : number
		end

		record EventTrigger
			new : function() : EventTrigger
			new : function(time : number, pos : Vec2f) : EventTrigger
			time : number
			pos : Vec2f
		end
	end

	type : Type

	record WithComponentParamsParam
		id : string
		tag : string
		tooltip : string
		tooltipModifierInputAction : string -- append this IA's key to the tooltip (regardless of what the key currently does)
		forceFocusable : boolean
		disableFocusableRecursive : boolean
		enabled : boolean
		item : TreeNodeId
		styleSheet : StyleSheet
	end

	WithComponentParams : function(WithComponentParamsParam, ?any) : TreeNodeId

	record FloatingLayoutParam
		id : string
		focusTraversalOrientation : Type.Orientation
		children : {TreeNodeId}
	end

	record FloatingLayoutChildParam
		h : number
		v : number
		overflowMode : boolean
		localKey : string
		item : TreeNodeId
	end

	FloatingLayout: Recipe<FloatingLayoutParam>
	FloatingLayoutChild : Recipe<FloatingLayoutChildParam>


	record AbsoluteLayoutChildParam
		localKey : string
		item : TreeNodeId
	end

	AbsoluteLayout : function({TreeNodeId}) : TreeNodeId
	AbsoluteLayoutChild : Recipe<AbsoluteLayoutChildParam>

	record BoxLayoutParam
		id : string
		children : {TreeNodeId}
		child : TreeNodeId -- shortcut to setting children = {child}
		orientation : Type.Orientation
	end

	BoxLayout : Recipe<BoxLayoutParam>

	record FlowLayoutParam
		children : {TreeNodeId}
	end

	FlowLayout : Recipe<FlowLayoutParam>

	record ChartParam
		xAxisLabelFormatter : function(number) : string
		yAxisLabelFormatter : function(number) : string
		xAxisMarkers : {number}
		yAxisMarkers : {number}
		xAxisMin : number
		xAxisMax : number
		yAxisMin : number
		yAxisMax : number
	end

	record SeriesParam
		enum Type
			"LINE"
			"LINE_STEP"
			"STACKED_LINE"
			"BAR"
			"STACKED_BAR"
		end

		label : string
		type : Type
		color : {Vec4f}
		lineWidth : number
		xValues : {number}
		yValues : {number}
		gradientFill: boolean -- adds a color gradient below the line (only available for Type LINE at the moment)
	end

	-- Note: Chart uses tooltips internally and thus ignores tooltips passed via 'meta'
	Chart : Recipe<ChartParam>
	Series : Recipe<SeriesParam>

	record ListParam
		drawBackground : boolean
		orientation : Type.Orientation
		behavior : Type.ListBehavior
		cycle : boolean

		deselectAllowed : boolean
		emitSignalOnReselect : boolean

		onHover : function(integer)
		onSelect : function(integer)
		onActivate : function(integer)

		horizontalScrollBarPolicy : Type.ScrollBarPolicy
		verticalScrollBarPolicy : Type.ScrollBarPolicy
		
		disableGamepadNavigation : boolean
		disableMouseScrolling : boolean

		children : {TreeNodeId}
		selectionIndex : integer

		keepSelectedVisible : boolean
	end

	List : Recipe<ListParam>

	record ScrollAreaParam
		content : TreeNodeId
		horizontalPolicy : Type.ScrollBarPolicy
		verticalPolicy : Type.ScrollBarPolicy
		disableGamepadNavigation : boolean
		disableMouseScrolling : boolean
		onScroll : function (Vec2i, Vec2i)
	end

	ScrollArea : Recipe<ScrollAreaParam>

	record ComponentParam
		layout : TreeNodeId
		name : string
		mouseTransparent : boolean
	end

	Component : Recipe<ComponentParam>

	record TextViewParam
		text : string
		inlineHintSupport : boolean
		useUnicodeCompatibilityFont : boolean
		tooltipWhenClipped : string
	end

	TextView : Recipe<TextViewParam>

	record RichTextViewParam
		text : string
		isHtml : boolean
		isMarkdown : boolean
	end

	RichTextView : Recipe<RichTextViewParam>

	record KeybindingHintDisplayParam
		inputAction : string
		source : ReactRefWrap
		sourceId : string
	end

	KeybindingHintDisplay : Recipe<KeybindingHintDisplayParam>

	record ParticleSystem2dParam
		emitters : {Builtin.Type.ParticleSystem2dEmitter}
	end

	ParticleSystem2d : Recipe<ParticleSystem2dParam>

	record ImageViewParam
		meta : Meta

		path : string
		scaling : Type.ImageViewScaling
		data : {integer}
		data_native : Vector<integer>
		flippedHorizontally : boolean
		size : Vec2i
		coord : Vec2i
		numFrames : integer
		frame : integer
		reverseAnimation : boolean
		animationSpeed : integer
		waitNCycles : integer
		stopOnLastFrame : boolean
		animationFrameBottomToTop : boolean
		rotation : number
	end

	ImageView : Recipe<ImageViewParam>

	record ShaderQuadParam
		meta : Meta

		scaling : Type.ImageViewScaling
		path0 : string
		path1 : string
		path2 : string
		path3 : string

		eventTriggerR : Builtin.Type.EventTrigger
		eventTriggerG : Builtin.Type.EventTrigger
		eventTriggerB : Builtin.Type.EventTrigger
		eventTriggerA : Builtin.Type.EventTrigger
		eventTriggerBig : Builtin.Type.EventTrigger

		lightDirection : Vec3f
		lightStrength : number
		specularColor : Vec3f
		specularMixAmount : number
		animatedRippleStrength : number
		mouseGradDist : number
		mouseGradBaseStr : number
		mouseClickStr : number

		scrollBase : boolean
		useNormalMap : boolean
		useSpecularLighting : boolean
		useFullOpacity : boolean
		useAnimatedColorVariation : boolean
		useBaseColorVariation : boolean
		rippleEffectOnClick : boolean
		shineEffectOnClick : boolean
		mouseScrollHorizontal : boolean
		shineEffectOnBigEvent : boolean
		mouseGradAdditional : boolean
	end
	ShaderQuad : Recipe<ShaderQuadParam>

	record ButtonParam
		content : TreeNodeId
		onClick : function()
	end

	-- use initialValue if your ToggleButton is dumb (not referring to an external state)
	-- use value AND onValueChange your ToggleButton refers to a state (in the parent recipe of the checkBox)
	record ToggleButtonParam
		content : TreeNodeId
		onValueChange : function(integer)
		initialValue : integer
		value : integer
	end

	record ToggleButtonGroupChildParam
		content : TreeNodeId
		meta : Meta -- all transferred to ToggleButton inside ToggleButtonGroup!
	end

	record ToggleButtonGroupParam
		enum Layout
			"Horizontal" -- default, horizontal aligned buttins with individual widths
			"Vertical"  -- vertical aligned buttons with individual heights
			"Flow" -- horizontal aligned buttons with individual widths, but wrapping to next line if not enough space
			"Uniform" -- horizontal aligned buttons with equal widths, filling the available space
		end
		buttons : {ToggleButtonGroupChildParam}
		onValueChange : function(index : integer, value : integer)
		deselectAllowed : boolean -- default is false
		layout : Layout -- default is "Horizontal"
		separators : {integer:TreeNodeId}

		-- use -1 to avoid any selection at all (only working if deselectAllowed is set to true)
		initialSelected : integer
		selected : integer
	end

	record ToolButtonParam
		rendererComponentId : string -- defaults to "mainView"

		toolDefinition : IReactToolDefinition
		toolName : string -- can be used instead of toolDefinition for cases where the definition is not available

		toolVariant : string
		toolStack : ReactRefWrapApiT<ToolStackParam, ToolStackAPI>


		text : string
		content : TreeNodeId
		showFn : function()
		hideFn : function()
	end

	Button : Recipe<ButtonParam>
	ToggleButton : Recipe<ToggleButtonParam>
	ToggleButtonGroup : Recipe<ToggleButtonGroupParam>
	ToolButton : Recipe<ToolButtonParam>

	record DoubleSpinBoxApi
		startEditing : function(onStop : function())
	end
	record DoubleSpinBoxParam
		min : number -- nil: unbounded
		max : number -- nil: unbounded
		step : number
		value : number
		onValueChange : function(number)
		virtualKeyboardTitle : string
		virtualKeyboardDescription : string

		startInEditMode : boolean
		onStopEditMode: function()
	end

	DoubleSpinBox : RecipeWithApi<DoubleSpinBoxParam, DoubleSpinBoxApi>

	record TextInputFieldParam
		value : string
		resetValueOnCancel : boolean -- show initialValue on cancelling (default true. Does not trigger onValueChange)
		placeholderText : string
		filter : function(string) : boolean
		onEditingModeChange : function(boolean)
		onTyping : function(string)
		onValueChange : function(string)
		onCancel : function()
		showVirtualKeyboardOnFocus : boolean
		virtualKeyboardTitle : string
		virtualKeyboardDescription : string
		type : integer
		passwordMode : boolean
		acceptOnFocusLoss : boolean
		deselectOnFocusLost : boolean
		focusOnStartEditing : boolean
		popFocusOnStopEditing : boolean
		maxLength : integer
		displayOnly : boolean -- defaults to false
	end

	TextInputField : Recipe<TextInputFieldParam>

	record SliderParam
		min : integer
		max : integer
		step : integer
		pageStep : integer
		horizontal : boolean
		drawGroove : boolean
		disableGamepadNavigation : boolean
		withTicks : boolean -- defaults to false
		stepsForDynamicKeyRepeatSpeed : integer -- If range has at least that many steps, keeping keys pressed will increase repeat frequency. Default: 10, set -1 to disable entirely.

		initialValue : integer
		value : integer
		onValueChange : function(newValue : integer)
	end

	Slider : Recipe<SliderParam>

	record ColorPickerParam
		color : Vec3f
		onValueChange : function(Vec3f)
		onApply : function(Vec3f)
		showApplyButton : boolean
	end

	record ColorChooserParam
		colors : {Vec3f}
		useCustomColors : boolean
		onValueChange : function(Vec3f)
	end

	record ColorChooserButtonParam
		colors : {Vec3f}
		color : Vec3f
		onValueChange : function(Vec3f)
		resetButton : boolean
		innerResetButton : boolean
		image : string
		toolTipPosition : integer
	end

	ColorPicker : Recipe<ColorPickerParam>
	ColorChooser : Recipe<ColorChooserParam>
	ColorChooserButton : Recipe<ColorChooserButtonParam>

	record GradientLegendParam
		colors : table
		horizontal : boolean
		discrete : boolean
		internalLabels : boolean
	end

	GradientLegend : Recipe<GradientLegendParam>

	record ProgressBarParam
		value : number -- must be in [0, 1]!
		thresholds : {number} -- must be in [0, 1]!
		label : string
		applyGradient : boolean -- defaults to true
	end

	ProgressBar : Recipe<ProgressBarParam>

	-- use initialValue if your CheckBox is dumb (not referring to an external state)
	-- use value AND onValueChange your CheckBox refers to a state (in the parent recipe of the checkBox)
	record CheckBoxParam
		onValueChange : function(integer)
		triStateSupport : boolean -- nil defaults to false --> Note that this is only for toggling through when clicking, otherwise tristate is alwayws possible
		initialValue : integer
		value : integer
		label : string -- optional, click on text changes CheckBox state
		moveBoxRight : boolean -- default is false: Box is left, label is right
	end

	record ComboBoxParam
		value : integer|number|string
		items : {TreeNodeId}
		onValueChange : function(newValue : integer|number|string)
		onPopupChange : function(popupShown : boolean)
		compact : boolean -- defaults to false, decides about visual appearance
	end

	record ComboBoxItemParam
		value : integer|number|string
		content : TreeNodeId
		available : boolean
	end

	CheckBox : Recipe<CheckBoxParam>
	ComboBox : Recipe<ComboBoxParam>
	ComboBoxItem : Recipe<ComboBoxItemParam>

	record NativeFileDialogButtonParam
		content : TreeNodeId
		onOpen : function({string})
		title : string
		filters : {{string, string}}
		intiialPath : string
	end

	NativeFileDialogButton : Recipe<NativeFileDialogButtonParam>

	record DropComponentParam
		content : TreeNodeId
		onDrop : function({string})
	end

	DropComponent : Recipe<DropComponentParam>

	record RadialMenuChildParam
		icon : string
		onActivate : function()
		getInfoText : function() : string
		tag : string
	end

	record RadialMenuParam
		onHide : function()
		getNoSelectionInfoText : function() : string
		mouseSupport : boolean

		children : {TreeNodeId} -- of type Builtin.RadialMenuChild
	end

	RadialMenuChild : Recipe<RadialMenuChildParam>
	RadialMenu : Recipe<RadialMenuParam>

	record TabWidgetParam
		orientation : Type.TabOrientation -- default: TabOrientation.North
		deselectAllowed : boolean -- default: false
		indicatorsScrollable : boolean -- default: true, works only with orientation = Type.North and Type.South
		tabs : {TreeNodeId}
		showIndicators : boolean -- default: true
		onClose : function()

		initialValue : integer|number|string -- default: first child
		value : integer|number|string
		onValueChange : function(newValue : integer|number|string) -- value of selected child, nil if nothing is selected (only if deselectAllowed == true)
	end

	record TabWidgetChildParam
		localKey : string
		indicator : TreeNodeId
		item : TreeNodeId

		-- must be not nil and must be unique within their TabWidget
		-- note: index of tab inside parent TabWidget is NOT such a good idea, especially if your number of tabs might change
		value : integer|number|string
	end

	TabWidget : Recipe<TabWidgetParam>
	TabWidgetChild : Recipe<TabWidgetChildParam>

	record RowParam
		cells : {TreeNodeId}
	end

	record TableLayoutParam
		id : string
		columnWeights : {number}
		rows : {TreeNodeId} -- instances of Builtin.Row
	end

	Row : Recipe<RowParam>
	TableLayout : Recipe<TableLayoutParam>

	record TableCellParam
		rowKey : integer
		colKey : integer
		userParam : any
	end

	record TableCellParamT<T>
		rowKey : integer
		colKey : integer
		userParam : T
	end

	record ColumnDescParam
		name : string
		tooltip : string
		path : string
		headerStyleClass : string
		weight : number
		recipe : IRecipe -- with arg of type Builtin.TableCellParam

		--- Get value to be used when sorting the table at C++.
		--- Sorting the table from C++ will use lang_util.compareStrings() to compare strings that are not themselves keys inside a table.
		--- For example, this will cause "Train 2" to be sorted before "Train 10".
		--- If needed, you can opt-out of this string comparison behavior by setting forceLexicographicalStringComparison = true.
		getCompareValue : function(rowKey : integer) : any

		--- Force lexicographical string comparison for all strings (causing e.g. "Train 10" before "Train 2")
		forceLexicographicalStringComparison : boolean
	end

	record DataTableApi
		-- note that this will not work in the 1st frame. You should always set
		-- for initial selection, use preferredInitialSelectionRowKey
		scrollToRowKey : function(rowKey : integer, forceTopAlign : boolean)
	end
	record DataTableParam
		columns : {TreeNodeId} -- instances of type Builtin.ColumnDesc
		rowKeys : {integer}
		preferredInitialSelectionRowKey : integer
		disableSortKey : boolean
		iaSort : string -- InputAction key to change sorting (default: IA_OPTION2)

		--- Deprecated: Function for table sorting. Prefer ColumnDescParam.getCompareValue instead.
		compareFn : function(colIndex : integer, rowKeyA : integer, rowKeyB : integer) : boolean

		userParam : any -- Input param given to *NEWLY CREATED* cells. Existing cells will *NOT* be updated! (-> use constants or pass a ref and read onStep inside the cell)
		fnUserFilter : function(integer) : boolean
		initialSortColumn: {integer, boolean} -- 1-based index of initial column, true if ASC, false if DESC
		onSortColumnChange : function(columnIndex : integer, ascending : boolean)

		--- Removed. Use weight of ColumDesc instead.
		columnWeights : {number}

		scrollPolicyHorizontal : Type.ScrollBarPolicy
		scrollPolicyVertical : Type.ScrollBarPolicy
		keyboardNavigation : boolean -- use arrow keys to navigate cells (instead of controlling scrollbars directly)
	end

	ColumnDesc : Recipe<ColumnDescParam>
	DataTable : RecipeWithApi<DataTableParam, DataTableApi>

	record WindowParam
		title : string
		onClose : function()
		closable : boolean
		movable : boolean
		pinnable : boolean
		pinned : boolean
		autoFocusOnBecomingVisible : boolean
		autoVisibilityOnFocusChange : boolean
		content : TreeNodeId
		initialX : number
		initialY : number
		titleEditable : boolean
		onTitleChange : function(string)
		locateVisible : boolean
		onLocate : function()
		onPinned : function(boolean)
		id : string
		tool : string
		expanded : boolean -- if true, specify expanded size with a css rule using !window-expanded, furthermore: !window-collapsed is set when returning from expanded mode (but not initially)
		compact : boolean -- if true, the content fills the entire window. Title bar gets reduced to some button (via !window-compact css rules) and overlaps with the content.
		emptyNameAllowed : boolean -- defaults to true
		inputActionBubbleUpFilter : Type.InputActionBubbleUpFilter
		header : TreeNodeId
	end

	record WindowContainerDelegateParam
		redirectToComponentIdHack : string
	end

	record WindowAPI
		-- note that if these reuse a window, they do *not* change its visibility
		addSingletonWindow : function<T>(Recipe<T>, params : T)
		addSingletonWindow : function<T, A>(RecipeWithApi<T, A>, params? : T)
		addWindow : function<T>(Recipe<T>, key : string, params : T)

		-- note that these only move the window in z order, they do *not* change its visibility
		moveSingletonWindowToFront : function(IRecipe)
		moveSingletonWindowToFront : function<T>(Recipe<T>)
		moveSingletonWindowToFront : function<T, A>(RecipeWithApi<T, A>)
		moveWindowToFront : function(IRecipe, key : string)
		moveWindowToFront : function<T>(Recipe<T>, key : string)

		removeAllWindows : function<T>(Recipe<T>)
		removeAllWindows : function<T, A>(?RecipeWithApi<T, A>)
		removeWindow : function<T>(Recipe<T>, key : string)
	end

	Window : Recipe<WindowParam>
	WindowContainerDelegate : RecipeWithApi<WindowContainerDelegateParam, WindowAPI>

	record ToolStackContext<T>
		setActionFn : function(actionFn? : (function() : TreeNodeId), key2? : string)
		popSelf : function() -- shortcut to toolStackApi.pop(recipe, key)
		setVariantOverride : function(string)
	end
	record ToolStackAPI
		push : function<T>(ReactToolDefinition<T>, key : string, params? : T, allowStacking : boolean)
		pop : function<T>(ReactToolDefinition<T>, key : string)
		pop : function(tool : IReactToolDefinition, key : string)
		clear : function()
		setActionsDisabled : function(block : boolean) -- start/end behaving as if actionFn would always be nil
		getActiveTool : function() : IReactToolDefinition, string
	end
	record ToolStackParam
		rendererComponent : ReactRefWrapApiT<Builtin.RendererComponentParam, Builtin.RenderComponentAPI>

		defaultTool : ReactToolDefinition
		defaultToolParam : any
		defaultToolKey : string

		showDebugVisualization : boolean
	end
	ToolStack : RecipeWithApi<ToolStackParam, ToolStackAPI>

	record HudIconParam
		entity : Engine.Entity
		index : integer
		details : Gui.SelectionDetails

		internalLayer : integer
		internalPhysicsImpact : integer
	end

	record HudIconChildConfigParam
		item : TreeNodeId
		selectorSupport : boolean -- true to allow selector hover event while mouse hovers the item. nil to inherit from parent (root defaults to true).
		
		overrideSelectionDetails : boolean -- true to override selectionDetails for the above feature, false to use the one from HudIconParamT. nil to inherit from parent (root defaults to false)
		selectionDetails : Gui.SelectionDetails -- if overrideSelectionDetails == true, the selectionDetails to be used
	end

	record HudIconManagerConfigParam<T>
		userParam : T
		masterRecipe : Recipe2<HudIconParam, T>
		--- List components for which the HUD icons will be created and shown
		-- Subconstruction filter only applies to subconstruction that are of no other type
		preFilter : {Engine.ComponentType}

		--- In case you have TransportVehicle in you preFilter, this additionally filters for its carriers
		preFilterTvCarriers : {Carrier}
		showCosts : boolean
		showIncome : boolean
		incomeSFX : {FilePath} -- only active if showIncome is true
		costsRenderDistance : number
		transportVehiclePainter : any -- variant nil|LineVehicleColor|TrafficColor|EmissionEmitterColor|MaintainedTransportVehicleColor
		fallbackColor : LayerConfig.ColorPassFn.FallbackColor -- should be set whenever transportVehiclePainter is provided
		localKey : string
		visibilityThresholds : Builtin.Type.VisibilityThresholds
		vehicleIconOffsets : {Carrier : Vec3f}
	end

	HudIconManagerConfig : Recipe<HudIconManagerConfigParam<any>>
	UseDefaultHudIcon : Recipe<HudIconParam>
	HudIconChildConfig : Recipe<HudIconChildConfigParam>


	record RendererComponentParam
		toolStack : ReactRefWrapApiT<ToolStackParam, ToolStackAPI>
		redirectToComponentIdHack : string
	end

	record RenderComponentAPI
		bindAction : function(ref : ReactRefWrap, (function(): TreeNodeId), key2? : string)
		unbindAction : function(ref : ReactRefWrap)
	end

	record EntityRendererComponentParams
		entity : Engine.Entity
	end

	record EdgeRenderableParam
		edges : {Type.EdgeRenderable.Edge}
		ignoreDepth : boolean
	end

	record MissionArrowRenderableParam
		arrows : {Type.MissionArrowRenderable.Arrow}
	end

	RendererComponent : RecipeWithApi<RendererComponentParam, RenderComponentAPI>
	EntityRendererComponent : Recipe<EntityRendererComponentParams>
	EdgeRenderable : Recipe<EdgeRenderableParam>
	MissionArrowRenderable : Recipe<MissionArrowRenderableParam>

	enum TerrainCirclePolicy
		"FocusSelection"
		"Always"
		"IfNoEntity"
		"Never"
	end

	record ActionDescriptorParam
		tool : string
		layer : string
		terrainCirclePolicy : TerrainCirclePolicy
		highlightedEntities : {Engine.Entity}
		crosshair : boolean
		parent : ReactNodeRef
		onBack : function()
		horizontalPromptList : boolean
		children : {TreeNodeId}
	end

	record ActionTooltipParam<T>
		recipe : Recipe<T>
		param : T
	end

	record ConstructionActionParam
		modifierColor : Type.ConstructionAction.ModifierColor
		constructionBuilder : Type.ConstructionAction.ConstructionBuilder
		streetEdgeBuilder : Type.ConstructionAction.StreetEdgeBuilder
		trackEdgeBuilder : Type.ConstructionAction.TrackEdgeBuilder
		streetEdgeNodeModifier : Type.ConstructionAction.StreetEdgeNodeModifier
		trackEdgeModifier : Type.ConstructionAction.TrackEdgeModifier
		edgeObjectBuilder : Type.ConstructionAction.EdgeObjectBuilder
		laneModifier : Type.ConstructionAction.LaneModifier
		crosswalkModifier : Type.ConstructionAction.CrosswalkModifier
		terrainModifier : Type.ConstructionAction.TerrainModifier
		terrainPainter : Type.ConstructionAction.TerrainPainter
		assetBrush : Type.ConstructionAction.AssetBrush
		townBuilder : Type.ConstructionAction.TownBuilder
		bulldozer : Type.ConstructionAction.Bulldozer
		moduleBuilder : Type.ConstructionAction.ModuleBuilder
		moduleBulldozer : Type.ConstructionAction.ModuleBulldozer

		getProposalStringsFn : function(proposal : Proposal, proposalData : ProposalData) : {string}

		inputActions : {string : string}
		inputActionsHandler : function(string)
		inputActionPrompts : {string : string}
		inputActionActive : {string : boolean}
		preventFocusStealFromIds : {string}
	end

	ActionDescriptor : Recipe<ActionDescriptorParam>
	ActionTooltip : function<T>(ActionTooltipParam<T>) : TreeNodeId
	ConstructionAction : Recipe<ConstructionActionParam>

	record SimpleInputActionsParam
		inputActions : {string : string}
		inputActionsHandler : function(string)		
	end
	SimpleInputActions : Recipe<SimpleInputActionsParam>

	record SelectorParam
		onSelect : function(entity : Engine.Entity, indices : {integer}, details : Gui.SelectionDetails) : boolean
		onSelectSecondary : function(entity : Engine.Entity, indices : {integer}, details : Gui.SelectionDetails)  : boolean
		onHover : function(entity : Engine.Entity, indices : {integer}, details : Gui.SelectionDetails)
		filter : function(entity : Engine.Entity)
		terminalFilter : function(stationGroupEntity : Engine.Entity, stationTerminal : StationTerminal, flatTerminalIndex : integer)
		lineViewerSupport : boolean
		stopOnMenuBack : boolean
		onProcessMouseEvent : function(evt : Gui.Mouse.Event) : boolean

		selectionColor : Vec4f
		selectionOutlineColor : Vec4f
		selectionOutlineColor1 : Vec4f

		circleBorderColor : Vec4f
		circleFillColor : Vec4f
		circleBorderWidth : number
		circleAnimEasing : Easing
		circleAnimDuration : number

		crosshairColor : Vec4f
	end

	Selector : Recipe<SelectorParam>

	record FullScreenComponentParam<T>
		recipe : Recipe<T>
		param : T
	end

	FullScreenComponent : function<T>(FullScreenComponentParam<T>) : TreeNodeId

	record LineViewerParam
		selectable : boolean
		carriers : {Carrier}
		highlightedLine : Engine.Entity
		highlightedLineStop : integer
		highlightedLineWaypoint : integer
		showTerminals : boolean
		highlightedTerminal : StationTerminal
		maxSnapFactorView : number
		maxSnapFactorWorld : number
		fadingMinHeight : number
		fadingDeltaHeight : number
		highlightedTerminalNodes : {{Engine.Entity, StationTerminal}}
		showLineTerminalsFor : Engine.Entity
		highlightStop : Gui.SelectionDetails.Stop

		--- waypoint to highlight (line entity, zero-based stopIndex, waypoint tag)
		highlightWaypoint : {Engine.Entity, integer, integer}

		snapPreview : Gui.SelectionDetails.TransportNetworkEdge
		showLines : {Builtin.Type.LineVisualization}
		hiddenLinesTransparent : boolean -- default is true --> if set to false, the lines are completely invisible (refers to all the lines filtered away with "showLines")
		continuousRenderLine : Engine.Entity
		preferLineOverTransportNetworkEdge : boolean -- default is true --> if set to false, it enables building waypoints on (already existing) lines
	end

	record ProposalViewerParam
		simpleProposal : SimpleProposal
		proposal : Proposal
		controlPointInfo : Type.ControlPointInfo
		onCreateProposalData : function(ProposalData, Proposal)
		entityForRefundableContext : Engine.Entity
		proposalId : string
	end

	record MapPreviewCompParam
		mapColoring : PreviewColoring
		showMapSize : boolean
		showTownAndIndustryCount : boolean
		showBiomesColors : boolean
		inputMap : GameMap
		mode : any -- HeighmapGenerationMode | TownIndustryGenerationMode
		locationsConfig : BaseConfig.Locations
		economy : string
		onReady : function(map : GameMap, feedback : {string})
		onTownConnectionsChanged : function({{integer, integer}})

		-- use this when creating for the 1st time (instead of recomputing)
		initialMap : GameMap
	end

	record NodeViewerParam
		nodeConfig : {Engine.Entity : {integer, Vec4f}}
	end

	NodeViewer : Recipe<NodeViewerParam>
	LineViewer : Recipe<LineViewerParam>
	ProposalViewer : Recipe<ProposalViewerParam>
	MapPreviewComp : Recipe<MapPreviewCompParam>

	LayerConfig : Recipe<LayerConfig>



	interface ICompParam
		entity : Engine.Entity
	end

	--- __DEPRECATED__
	-- record RailroadCrossingCompParam is ICompParam end

	--- __DEPRECATED__
	-- record SignalCompParam is ICompParam end

	--- __DEPRECATED__
	-- RailroadCrossingComp : Recipe<RailroadCrossingCompParam>

	--- __DEPRECATED__
	-- SignalComp : Recipe<SignalCompParam>




	record ReactAdapterHost end

	record ReactAdapterHostEventParam
		component : ReactAdapterHost
		type : string
		param : any
	end

	record ReactAdapterGuestContainerAPI
		add : function(host : ReactAdapterHost, recipeFn : Recipe, recipeParam : any)
		remove : function(host : ReactAdapterHost)
	end

	ReactAdapterGuestContainer : RecipeWithApi0<ReactAdapterGuestContainerAPI>

	--- Container for the pause menu.
	--- Consider the pause menu a blackbox. (it lives in its own non-moddable lua State and has access to otherwise unavailable APIs)
	PauseMenuHost : Recipe0
end

recordDef = false
