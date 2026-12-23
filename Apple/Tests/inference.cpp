#include "../Phone/Inference.h"
#include <iostream>
int main(int argc, char **argv) {
    if (argc != 3) return 1;
    char output[4096] = {};
    int result = repwave_generate(argv[1], argv[2], output, 4096);
    std::cout << output << std::endl;
    return result;
}
