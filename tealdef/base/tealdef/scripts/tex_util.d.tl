recordDef = true

global record TexUtil
	enum TexType
		--- 2D texture
		"TWOD"
		--- Cube map texture
		"CUBE_MAP"
		--- 2D array texture
		"TWOD_ARRAY"
		--- 3D texture
		"THREED"
	end

	enum MagFilterMode
		--- Nearest-neighbor magnification
		"NEAREST"
		--- Linear magnification
		"LINEAR"
	end

	enum MinFilterMode
		--- Nearest-neighbor minification
		"NEAREST"
		--- Linear minification
		"LINEAR"
		--- Linear minification with linear mipmap interpolation
		"LINEAR_MIPMAP_LINEAR"
		--- Linear minification with nearest mipmap selection
		"LINEAR_MIPMAP_NEAREST"
		--- Nearest-neighbor minification with nearest mipmap selection
		"NEAREST_MIPMAP_NEAREST"
	end

	enum WrapMode
		--- Repeat the texture
		"REPEAT"
		--- Clamp to the edge of the texture
		"CLAMP_TO_EDGE"
		--- Mirror and repeat the texture
		"MIRROR_REPEAT"
	end

	record TextureDesc
		--- Texture dimensionality type
		type : TexType
		--- Path to the texture file
		fileName : string
		--- Magnification filter mode
		magFilter : MagFilterMode
		--- Minification filter mode
		minFilter : MinFilterMode
		--- Horizontal (S) wrap mode
		wrapS : WrapMode
		--- Vertical (T) wrap mode
		wrapT : WrapMode
		--- Alpha scale factor applied during mipmap generation
		mipmapAlphaScale : number
		--- Whether compression is allowed for this texture
		compressionAllowed : boolean
		--- Whether to use only the red and green channels
		redGreen : boolean
		--- Whether the texture may be scaled down
		scaleDownAllowed : boolean
	end

	--- Create a material index texture description.
	-- @param fileName path to the texture file
	-- @param wrapS horizontal wrap mode
	-- @param wrapT vertical wrap mode
	-- @return texture description
	makeMaterialIndexTexture : function(fileName : string, wrapS : WrapMode, wrapT : WrapMode) : TextureDesc
	--- Create a linear-filtered, clamped texture description.
	-- @param fileName path to the texture file
	-- @param compressionAllowed whether compression is allowed
	-- @param scaleDownAllowed whether the texture may be scaled down
	-- @param redGreen whether to use only red and green channels
	-- @param texType texture dimensionality type
	-- @return texture description
	makeTextureLinearClamp : function(fileName : string, compressionAllowed : boolean, scaleDownAllowed? : boolean, redGreen? : boolean, texType? : TexType) : TextureDesc
	--- Create a mipmapped, repeating texture description.
	-- @param fileName path to the texture file
	-- @param compressionAllowed whether compression is allowed
	-- @param scaleDownAllowed whether the texture may be scaled down
	-- @param redGreen whether to use only red and green channels
	-- @param texType texture dimensionality type
	-- @return texture description
	makeTextureMipmapRepeat : function(fileName : string, compressionAllowed : boolean, scaleDownAllowed? : boolean, redGreen? : boolean, texType? : TexType) : TextureDesc
	--- Create a mipmapped, clamped texture description.
	-- @param fileName path to the texture file
	-- @param compressionAllowed whether compression is allowed
	-- @param scaleDownAllowed whether the texture may be scaled down
	-- @param redGreen whether to use only red and green channels
	-- @param texType texture dimensionality type
	-- @return texture description
	makeTextureMipmapClamp : function(fileName : string, compressionAllowed : boolean, scaleDownAllowed? : boolean, redGreen? : boolean, texType? : TexType) : TextureDesc
	--- Create a mipmapped, vertically-clamped texture description.
	-- @param fileName path to the texture file
	-- @param compressionAllowed whether compression is allowed
	-- @param scaleDownAllowed whether the texture may be scaled down
	-- @param redGreen whether to use only red and green channels
	-- @param texType texture dimensionality type
	-- @return texture description
	makeTextureMipmapClampVertical : function(fileName : string, compressionAllowed : boolean, scaleDownAllowed? : boolean, redGreen? : boolean, texType? : TexType) : TextureDesc
end

recordDef = false
