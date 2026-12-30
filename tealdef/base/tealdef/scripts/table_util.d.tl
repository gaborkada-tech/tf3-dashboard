recordDef = true

global record TableUtil
	deepEquals : function(arg1 : any, arg2 : any, allowFunctions? : boolean, key? : any) : boolean
	copy : function<T>(obj : T) : T
	shallowCopy : function<T>(obj : T) : T
	arrayFind : function<T>(arr : {T}, value : T) : integer
	arrayFindIf : function<T>(arr : {T}, pred : function(T) : boolean) : integer
	arrayRemove : function<T>(arr : {T}, value : T) : boolean
	arrayContains : function<T>(arr : {T}, value : T) : boolean
	find : function<K, V>(dict : {{K, V}}, key : K) : V
	concatenate : function<T>(...: {T}): {T}
	merge : function<T, V>(... : { T : V }) : { T : V } -- if same key is in multiple tables, the last one wins.
	removeDuplicates : function<T>(arr : { T }) : { T }
end

recordDef = false
