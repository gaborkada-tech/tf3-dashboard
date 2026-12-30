recordDef = true

global record LayerColors
	record Fallback
		Surface : GResColor
		Details : GResColor
	end

	record SignConfig
		RenderDistance : number
		BackgroundColor : GResColor
		Color : GResColor
	end

	record CargoConfig
		Sign : SignConfig
		Voronoi : GResColorArray
		Fallback : Fallback
	end
	Cargo : CargoConfig

	record PublicTransportConfig
		Sign : SignConfig
		Voronoi : GResColorArray
		Fallback : Fallback
	end
	PublicTransport : PublicTransportConfig

	record CargoFlowConfig
		PlayerTransport : GResColorRange
		Sign : SignConfig
		Fallback : Fallback

		record Color3D
			Actual : GResColorArray
			Potential : GResColorArray
		end
		Suppliers3D : Color3D
		Consumers3D : Color3D
	end
	CargoFlow : CargoFlowConfig

	record CivilizationColors
		Industry : GResColor
		Voronoi : GResColorArray
		Fallback : Fallback
	end
	Civilization : CivilizationColors

	record InfrastructureColors
		Speed : {GResColor, GResColor, GResColor}
		Tunnel : GResColor
		Sign : SignConfig
		Fallback : Fallback
	end
	Infrastructure : InfrastructureColors

	record PassengerFlowConfig
		Origin : GResColorRange
		Destination : GResColorRange
		PrivateTransport : GResColorRange
		PublicTransport : GResColorRange
		Sign : SignConfig
		Fallback : Fallback
	end
	PassengerFlow : PassengerFlowConfig

	record NoiseColors
		Impact : GResColorRange
		Emission : GResColorRange
		EmissionGood : GResColorRange
		Average : GResColorArray
		Fallback : Fallback
	end
	Noise : NoiseColors

	record PollutionColors
		Emission : GResColorRange
		EmissionGood : GResColorRange
		Average : GResColorArray
		Voronoi : GResColorArray
		Fallback : Fallback
	end
	Pollution : PollutionColors

	record TerrainConfig
		record Contour
			color : GResColor
			level : integer -- <length unit> over sea
			thickness : number
			fadeDistance : number
		end
		Contours : {Contour}
		ContoursImperial : {Contour}

		Base : GResColor
		Fallback : Fallback
		TownBuilding : GResColor
		Vehicle : GResColor
		Industry : GResColor
		Station : GResColor
		Water : GResColor
		NavigableWater : GResColor
		HeightMap : GResColorArray
	end
	Terrain : TerrainConfig

	record TrafficColors
		Fluid : GResColor
		Intermediate : GResColor
		Jammed : GResColor
		Tunnel : GResColor
		Fallback : Fallback
	end
	Traffic : TrafficColors

	record ConstructionColors
		Voronoi : GResColorArray
		Fallback : Fallback
	end
	Construction : ConstructionColors
end

recordDef = false
