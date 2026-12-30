recordDef = true

global record ConstructionUtilSerialized
	-- Plain lua table type definitions for construction resource scripts.
	-- These types describe the format of lua tables produced by construction scripts
	-- and read by C++ via converters. They must NOT reference C++ userdata types.

	record ScriptRef
		fileName : string
		params : table
	end

	enum TransportMode
		"PERSON"
		"CARGO"
		"CAR"
		"BUS"
		"TRUCK"
		"TRAM"
		"ELECTRIC_TRAM"
		"TRAIN"
		"ELECTRIC_TRAIN"
		"AIRCRAFT"
		"SHIP"
		"SMALL_AIRCRAFT"
		"SMALL_SHIP"
		"HELICOPTER"
		"TRAM_TRACK"
		"ELECTRIC_TRAM_TRACK"
	end

	enum BaseEdgeType
		"NORMAL"
		"BRIDGE"
		"TUNNEL"
	end

	record CatchmentArea
		position : Vec3Serialized.Vec3
		radius : number
	end

	record CargoTypeSet
		cargoClassesIncluded : {string}
		cargoClassesExcluded : {string}
		cargoTypesIncluded : {string}
		cargoTypesExcluded : {string}
	end

	record SlotConfig
		maxModules : integer
		message : string
		skipCollisionCheck : boolean
	end

	record StreetTerminal
		capacity : integer
		cargo : boolean
		passengers : boolean
		cargoLoad : boolean
		passengersLoad : boolean
		cargoUnload : boolean
		passengersUnload : boolean
		comfortFactor : number
		wantSymmetric : boolean
		catchmentArea : CatchmentArea
		cargoTransferSpeeds : {TerminalDef.CargoTransferSpeed}
	end

	record GeneratedDataGroup
		type GeneratedCurve = {string : {{{number}}}}
		curves : GeneratedCurve
		models : {string : {Mat4Serialized.Mat4}}
	end

	type GeneratedData = {string : GeneratedDataGroup}

	record ModuleUpdateFnParams
		record Module
			updateScript : ScriptRef
			metadata : any
			name : string
			variant : integer
		end
		seed : integer
		modules : {integer : Module}
	end

	record ModuleGetModelsFnParams
	end

	record TransformedModel
		id : string
		transf : Mat4Serialized.Mat4
		tag : string
	end

	record GroundFace
	end

	record TerrainAlignmentList
		enum AlignmentType
			"EQUAL"
			"LESS"
			"GREATER"
		end
		type : AlignmentType
		faces : { { {number, number, number} } }
		slopeLow : number
		slopeHigh : number
	end

	record Slot
		id : integer
		transf : Mat4Serialized.Mat4
		type : string
		spacing : {number, number, number, number}
		height : number
		shape : integer
		autoFill : boolean
		alignToTerrain : boolean
		replaceable : boolean
	end

	type ConstructionTemplateResult = {integer : string}

	record Depot
		catchmentArea : CatchmentArea
		transportModes : {TransportMode}
		maintenancePool : integer
	end

	record Industry
		productionLevel : integer
		maxLevel : integer
	end

	enum EdgeListType
		"STREET"
		"TRACK"
	end

	record EdgeList
		edgeType : BaseEdgeType
		edgeTypeName : string
		type : EdgeListType
		edges : { {Vec3Serialized.Vec3, Vec3Serialized.Vec3} }
		snapNodes : {integer}
		freeNodes : {integer}
		trafficLightYes : {integer}
		trafficLightNo : {integer}
		tag2nodes : {string : {integer}}
		alignTerrain : boolean
	end

	record LaneList
		transf : Mat4Serialized.Mat4
		transportModes : {TransportMode}
		speedLimit : number
		nodes : {{Vec3Serialized.Vec3, Vec3Serialized.Vec3, number}}
		linkable : boolean
		pedestrianWalkPenalty : number
		forwardOnly : boolean
		needsReservation : boolean
	end

	record RunwayDef
		type : string
		node : {number, number}
		edges : { {number, number} }
	end

	record TerminalDef
		record CargoTransferSpeed
			cargoTypeSet : CargoTypeSet
			loadSpeedModifier : number
			length : number
		end

		comfortFactor : number
		personEdges : {{integer, integer}}
		capacity : integer
		cargoTransferSpeeds : {CargoTransferSpeed}
	end

	record StationDef
		record Pool
			capacity : integer
			edges : {{integer, integer}}
		end

		pool : Pool
		terminals : {TerminalDef}
	end

	record StockRules
		input : {{integer}} -- orRule to stock to amount
		output : {string : integer}
		capacity : integer
	end

	record Stocks
		enum StockType
			"INPUT_STOCK"
			"OUTPUT_STOCK"
			"STORAGE_STOCK"
		end
		type : StockType
		cargoType : string
		capacity : integer
	end

	record SubConstruction
		models : {TransformedModel}
		groundFaces : {GroundFace}
		colliders : {ColliderUtilSerialized.Collider}
		depot : Depot
		terrainAlignmentLists : {TerrainAlignmentList}
		laneLists : {LaneList}
		runways : {RunwayDef}
		station : StationDef
		industry : Industry
		rules: {StockRules}
		stocks : {Stocks}
		tag: integer
		metadata: table
	end

	record SnapPoint
		snapToBaseEdgeTypes : {EdgeListType}
		allowSnapToBaseEdgeEnds : boolean
		alignWithCoast : boolean
		placeAtTerrainHeight : boolean
		transf : Mat4Serialized.Mat4
		transportModes : {TransportMode}
	end

	interface IConstructionResult
		subconstructions : {SubConstruction}

		metadata : table

		snapPoint : SnapPoint

		slots : {Slot}

		slotConfig : {string : SlotConfig}

		cost : number
		maintenanceCost : number
		streetTerminal : StreetTerminal
		bulldozeCost : number
		noCostAtAll : boolean -- disable all cost for the entire proposal

		-- Only used within constructWithModules
		terminateConstructionHook : function()
		callInvalidModules : boolean
	end

	record ConstructionResult is IConstructionResult
	end

	type ModelsFnData = { TransformedModel }

	addModelsAndGroups : function(params : any, group : GeneratedDataGroup, subconstruction : SubConstruction, tag? : string, transf2? : Mat4Serialized.Mat4)
end

recordDef = false
