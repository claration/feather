#pragma once
#include <string>
#include <utility>

namespace csign {

struct Failure {
	std::string message;
};

inline Failure fail(std::string message) {
	if (message.empty()) message = "unknown error";
	return Failure{std::move(message)};
}

struct Status {
	std::string error;
	
	Status() = default;
	Status(Failure f) : error(std::move(f.message)) {}
	
	bool ok() const { 
		return error.empty(); 
	}
};

template <class T>
struct Result {
	T value{};
	std::string error;
	
	Result() = default;
	Result(T&& v) : value(std::move(v)) {}
	Result(const T& v) : value(v) {}
	Result(Failure f) : error(std::move(f.message)) {}
	
	bool ok() const { 
		return error.empty(); 
	}
};

}  // namespace csign
