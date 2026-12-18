#pragma once
#include <string_view>

namespace douglass {
inline bool validBundleID(std::string_view id) {
    return !id.empty() && id.size()<500 && id.front()!='.' && id.back()!='.' &&
           id.find("..")==std::string_view::npos &&
           id.find_first_not_of("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-")==std::string_view::npos;
}

inline bool profileAllowsBundle(std::string_view pattern,std::string_view id) {
    if(!validBundleID(id))return false;
    if(pattern=="*")return true;
    if(!pattern.ends_with(".*"))return pattern==id;
    const auto prefix=pattern.substr(0,pattern.size()-1);
    return id.starts_with(prefix);
}

}
