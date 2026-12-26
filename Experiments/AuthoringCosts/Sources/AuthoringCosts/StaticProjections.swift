import SQL

// The same 20 columns in all three builders: columns, aliases, bindings and nested arithmetic.
// B is the package's builder. A and C are the reference builders of the tests.

func staticList() throws -> Select {
    try listSelect {
        d.id
        d.title.as("c1")
        Bind(.integer(2))
        d.size.adding(Literal(.integer(3))).as("c3")
        d.id
        d.title.as("c5")
        Bind(.integer(6))
        d.size.adding(Literal(.integer(7))).as("c7")
        d.id
        d.title.as("c9")
        Bind(.integer(10))
        d.size.adding(Literal(.integer(11))).as("c11")
        d.id
        d.title.as("c13")
        Bind(.integer(14))
        d.size.adding(Literal(.integer(15))).as("c15")
        d.id
        d.title.as("c17")
        Bind(.integer(18))
        d.size.adding(Literal(.integer(19))).as("c19")
    }.from(d)
}

func staticPack() throws -> Select {
    Select {
        d.id
        d.title.as("c1")
        Bind(.integer(2))
        d.size.adding(Literal(.integer(3))).as("c3")
        d.id
        d.title.as("c5")
        Bind(.integer(6))
        d.size.adding(Literal(.integer(7))).as("c7")
        d.id
        d.title.as("c9")
        Bind(.integer(10))
        d.size.adding(Literal(.integer(11))).as("c11")
        d.id
        d.title.as("c13")
        Bind(.integer(14))
        d.size.adding(Literal(.integer(15))).as("c15")
        d.id
        d.title.as("c17")
        Bind(.integer(18))
        d.size.adding(Literal(.integer(19))).as("c19")
    }.from(d)
}

func staticPartial() throws -> Select {
    try partialSelect {
        d.id
        d.title.as("c1")
        Bind(.integer(2))
        d.size.adding(Literal(.integer(3))).as("c3")
        d.id
        d.title.as("c5")
        Bind(.integer(6))
        d.size.adding(Literal(.integer(7))).as("c7")
        d.id
        d.title.as("c9")
        Bind(.integer(10))
        d.size.adding(Literal(.integer(11))).as("c11")
        d.id
        d.title.as("c13")
        Bind(.integer(14))
        d.size.adding(Literal(.integer(15))).as("c15")
        d.id
        d.title.as("c17")
        Bind(.integer(18))
        d.size.adding(Literal(.integer(19))).as("c19")
    }.from(d)
}
