#pragma once

#include "csign/result.hpp"

#define CS_JOIN_(a, b) a##b
#define CS_JOIN(a, b) CS_JOIN_(a, b)

#define CS_TRY(expr)                                                  \
    do {                                                              \
        auto&& cs_status_ = (expr);                                   \
        if (!cs_status_.ok()) return ::csign::fail(cs_status_.error); \
    } while (0)

#define CS_ASSIGN(decl, expr)                                                                       \
    auto CS_JOIN(cs_result_, __LINE__) = (expr);                                                    \
    if (!CS_JOIN(cs_result_, __LINE__).ok())                                                        \
        return ::csign::fail(std::move(CS_JOIN(cs_result_, __LINE__).error));                       \
    decl = std::move(CS_JOIN(cs_result_, __LINE__).value)
