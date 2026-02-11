FROM ubuntu:22.04 AS opencv_builder

ENV OPENCV_VERSION=4.9.0
ENV INSTALL_DIR=/usr/local
ENV ACTUAL_OPENCV_JAR_NAME="opencv-490.jar"
ENV ACTUAL_OPENCV_LIB_NAME="libopencv_java490.so"

# Install only what's needed for compilation
RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
    cmake \
    git \
    openjdk-21-jdk \
    unzip \
    && echo "Core dependencies installed sucessfully."

RUN apt-get install -y --no-install-recommends \
    libjpeg-dev \
    libpng-dev \
    libtiff-dev \
    && echo "Image format libraries installed successfully." 
    
RUN apt-get install -y --no-install-recommends \
    libgtk-3-dev \
    libgl1-mesa-dev \
    libglu1-mesa-dev \
    libtbb-dev \
    libdc1394-dev \
    libatlas-base-dev \
    gfortran \
    python3-dev \
    python3-numpy \
    && echo "Other core dependencies installed successfully."


ENV JAVA_HOME=/usr/lib/jvm/java-21-openjdk-amd64
ENV PATH=$JAVA_HOME/bin:$PATH

# Download, extract, and copy OpenCV Java bindings
WORKDIR /opt/opencv_build

RUN git clone https://github.com/opencv/opencv.git -b ${OPENCV_VERSION} --depth 1 \
    && git clone https://github.com/opencv/opencv_contrib.git -b ${OPENCV_VERSION} --depth 1

WORKDIR /opt/opencv_build/opencv/build

RUN cmake \
    -D CMAKE_BUILD_TYPE=RELEASE \
    -D CMAKE_INSTALL_PREFIX=${INSTALL_DIR} \
    -D BUILD_JAVA=ON \
    -D BUILD_FAT_JAVA_LIB=OFF \
    -D BUILD_SHARED_LIBS=OFF \
    -D OPENCV_EXTRA_MODULES_PATH=/opt/opencv_build/opencv_contrib/modules \
    -D BUILD_EXAMPLES=OFF \
    -D BUILD_TESTS=OFF \
    -D BUILD_PERF_TESTS=OFF \
    -D BUILD_opencv_python2=OFF \
    -D BUILD_opencv_python3=OFF \
    -D WITH_GTK_2_X=OFF \
    -D WITH_FFMPEG=ON \
    -D WITH_V4L=ON \
    ../


RUN make -j$(nproc) 
RUN make install

# Verify the specific artifacts exist
RUN ls -la ${INSTALL_DIR}/share/java/opencv4/${ACTUAL_OPENCV_JAR_NAME}

# Consolidate artifacts to a known location
RUN mkdir -p /opt/opencv_artifacts/lib && \
    cp ${INSTALL_DIR}/share/java/opencv4/${ACTUAL_OPENCV_JAR_NAME} /opt/opencv_artifacts/ && \
    find ${INSTALL_DIR} -name "${ACTUAL_OPENCV_LIB_NAME}" -exec cp {} /opt/opencv_artifacts/lib/ \;

# Base Runtime Image
# This will be the image pushed to GHCR that 'facedec' pulls
FROM public.ecr.aws/lambda/java:21

# Redefine ENVs for the runtime stage (ENVs don't persist across stages)
ENV ACTUAL_OPENCV_JAR_NAME="opencv-490.jar"
ENV ACTUAL_OPENCV_LIB_NAME="libopencv_java490.so"

WORKDIR /var/task

# Runtime optimization: Install only shared libraries (no -dev versions)
RUN microdnf update -y && microdnf install -y \
    libjpeg-turbo libpng libtiff mesa-libGL tbb \
    && microdnf clean all

# Copy compiled OpenCV artifacts
RUN mkdir -p /var/task/lib
COPY --from=opencv_builder /opt/opencv_artifacts/${ACTUAL_OPENCV_JAR_NAME} /var/task/
COPY --from=opencv_builder /opt/opencv_artifacts/lib/${ACTUAL_OPENCV_LIB_NAME} /var/task/lib/

# Set ENV for consumers
ENV JAVA_OPTS="-Djava.library.path=/var/task/lib -XX:TieredStopAtLevel=1"

