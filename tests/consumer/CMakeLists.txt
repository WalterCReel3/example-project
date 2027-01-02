# A consumer of the installed wreel package, configured by
# tests/consumer/run.cmake against a temporary prefix. It is not part of the
# project's own build.

cmake_minimum_required(VERSION 3.21)
project(wreel_consumer LANGUAGES CXX)

find_package(wreel CONFIG REQUIRED)

add_executable(consumer main.cc)
target_link_libraries(consumer PRIVATE wreel::gfx wreel::loaders)
