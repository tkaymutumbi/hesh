#include <QCoreApplication>
#include <QElapsedTimer>
#include <QTemporaryDir>
#include <QTextStream>
#include "app/Settings.hpp"
#include "devices/DeviceManager.hpp"

// Measures UI-thread work for opening devices and navigation on running devices.
// Browser rendering/network time is deliberately outside this core benchmark.
int main(int argc, char** argv)
{
    QCoreApplication app(argc, argv);
    QTextStream out(stdout);
    out << "devices,create_ms,navigation_ms\n";
    for (int count : {1, 10, 50}) {
        QTemporaryDir directory;
        Hesh::Settings settings("HeshPerf", "Devices", directory.filePath("settings.ini"));
        Hesh::DeviceManager manager(&settings);
        QList<Hesh::WebDevice*> devices;
        QElapsedTimer timer;
        timer.start();
        for (int i = 0; i < count; ++i)
            devices << manager.createWebDevice(QString::number(i), "Desktop", "https://example.com");
        const double create = timer.nsecsElapsed() / 1e6;
        timer.restart();
        for (int navigation = 0; navigation < 20; ++navigation)
            for (auto* device : devices)
                device->rememberUrl(QStringLiteral("https://example.com/page/%1").arg(navigation));
        // Include the final persistence cost, using the same public operation
        // in both versions. This also flushes any coalesced navigation updates.
        manager.stopDevice(devices.last()->id());
        out << count << ',' << create << ',' << timer.nsecsElapsed() / 1e6 << '\n';
    }
}
