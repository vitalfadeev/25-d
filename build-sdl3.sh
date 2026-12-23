#!/bin/sh

# deps for SDL3
sudo apt update && sudo apt install -y \
  build-essential cmake ninja-build pkg-config git \
  libdrm-dev libgbm-dev libegl1-mesa-dev libgles2-mesa-dev \
  libudev-dev libevdev-dev libdbus-1-dev libxkbcommon-dev \
  libasound2-dev

#
git clone https://github.com -b release-3.2.x
cd SDL

# Build SDL3 
cmake -B build -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DSDL_UNIX_CONSOLE_BUILD=ON \
  -DSDL_KMSDRM=ON \
  -DSDL_OPENGLES=ON \
  -DSDL_OPENGL=OFF \
  -DSDL_VULKAN=OFF

cmake --build build
sudo cmake --install build
sudo ldconfig

#
sudo usermod -aG video,render,input $USER
