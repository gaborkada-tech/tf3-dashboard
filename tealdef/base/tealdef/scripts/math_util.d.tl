recordDef = true

global record MathUtil
    lerp : function<T>(T, T, T) : T
    invLerp : function<T>(T, T, T) : T
    herp : function<T>(T, T, T, T, number) : T
    herpPrime : function<T>(T, T, T, T, number) : T
    randf : function(number, number) : number
    log2 : function(number) : number
    clamp : function<T>(T, T, T) : T
    map : function<T>(T, T, T, T, T) : T
    mapClamp : function<T>(T, T, T, T, T) : T
    round : function(number) : integer
    equal : function(number, number, number) : boolean
    llongMax : integer
    llongMin : integer
end

recordDef = false
