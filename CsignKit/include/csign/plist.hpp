#pragma once
#include "result.hpp"
#include <cstdint>
#include <map>
#include <string>
#include <utility>
#include <vector>

namespace csign {

using Bytes = std::vector<uint8_t>;

class Value {
public:
	enum class Type : unsigned { Null, Bool, Int, Real, String, Data, Date, Array, Dict };
	static constexpr Type Null = Type::Null;
	static constexpr Type Bool = Type::Bool;
	static constexpr Type Int = Type::Int;
	static constexpr Type Real = Type::Real;
	static constexpr Type String = Type::String;
	static constexpr Type Data = Type::Data;
	static constexpr Type Date = Type::Date;
	static constexpr Type Array = Type::Array;
	static constexpr Type Dict = Type::Dict;
	
	Type type = Null;
	int64_t i = 0;	// Bool, Int
	double r = 0;	// Real
	std::string s;	// String, Date (ISO 8601)
	Bytes d;		// Data
	std::vector<Value> a;
	std::map<std::string, Value> m;
	
	Value() = default;
	Value(bool v) : type(Bool), i(v) {}
	Value(int v) : type(Int), i(v) {}
	Value(int64_t v) : type(Int), i(v) {}
	Value(double v) : type(Real), r(v) {}
	Value(const char* v) : type(String), s(v) {}
	Value(std::string v) : type(String), s(std::move(v)) {}
	
	static Value dict() { 
		Value v; 
		v.type = Dict; 
		return v; 
	}
	
	static Value array() { 
		Value v;
		v.type = Array; 
		return v; 
	}
	
	static Value data(Bytes b) { 
		Value v; 
		v.type = Data; 
		v.d = std::move(b); 
		return v; 
	}
	
	Value& operator[](const std::string& k) { 
		if (type == Null) type = Dict; 
		return m[k]; 
	}
	
	const Value& operator[](const std::string& k) const;
	const Value* get(const std::string& k) const { 
		auto it = m.find(k); 
		return it == m.end() ? nullptr : &it->second; 
	}

	std::vector<std::pair<std::string, Value>> dictionaryEntries() const {
		return {m.begin(), m.end()};
	}
	
	void push(Value v) { 
		if (type == Null) type = Array; 
		a.push_back(std::move(v)); 
	}
	
	const std::string& str() const { 
		return s; 
	}
};

struct PlistEdit {
	bool remove = false;
	std::string path;
	Value value;
	
	static PlistEdit set(std::string path, Value v) { 
		PlistEdit e; 
		e.path = std::move(path); 
		e.value = std::move(v); 
		return e; 
	}
	
	static PlistEdit del(std::string path) { 
		PlistEdit e; 
		e.remove = true; 
		e.path = std::move(path); 
		return e; 
	}

	static Result<PlistEdit> parse(const std::string& arg);
};

Status applyEdit(Value& root, const PlistEdit& e);
Result<Value> parseJson(const std::string& text);
Result<Value> parsePlist(const Bytes& data);
std::string toXml(const Value& v);

}  // namespace csign
