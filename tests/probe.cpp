// Substitutes for vlc.exe on the Windows runner. Write only inside the test profile.
#include <fstream>
int main() {
    std::ofstream file("portable/probe.txt", std::ios::app);
    file << "saved\n";
    file.close();
    return file.fail() ? 1 : 0;
}
