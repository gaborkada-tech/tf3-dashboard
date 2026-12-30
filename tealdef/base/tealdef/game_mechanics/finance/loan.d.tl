recordDef = true

global enum LoanType
	"Small"
	"Medium"
	"Large"
	"ExtraLarge"
	"Custom"
end

global record Loan
	type : LoanType
	amount : integer
	duration : integer
	percentage : number
	lastPayDay : integer
	timesPaid : integer
	birthDay : integer
	cooldownUntil : integer
	id : integer
end

global record LoanTable
	availableLoans : {Loan}
	obtainedLoans : {Loan}
	freeId : integer
end

recordDef = false
