#include "SurfaceProbe.hpp"
#include <QImage>
#include <QDir>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QStandardPaths>

namespace Hesh {
SurfaceProbe::SurfaceProbe(QObject* parent) : QObject(parent) {
    const QByteArray signature = qgetenv("HYPRLAND_INSTANCE_SIGNATURE");
    if (signature.isEmpty()) {
        if (qEnvironmentVariableIsEmpty("HESH_INSTANCE")) watchMango();
        return;
    }
    const QString runtime = qEnvironmentVariable("XDG_RUNTIME_DIR");
    connect(&m_events, &QLocalSocket::readyRead, this, [this] {
        m_buffer += m_events.readAll();
        bool changed = false;
        int newline;
        while ((newline = m_buffer.indexOf('\n')) >= 0) {
            const QByteArray line = m_buffer.left(newline);
            m_buffer.remove(0, newline + 1);
            if (line.startsWith("workspacev2>>") || line.startsWith("focusedmonv2>>")
                || line.startsWith("activespecial>>") || line.startsWith("monitoraddedv2>>"))
                changed = true;
        }
        if (changed) emit desktopChanged();
    });
    m_events.connectToServer(runtime + "/hypr/" + QString::fromLatin1(signature) + "/.socket2.sock");
}
// Mango has no event socket, but `mmsg watch monitor <name>` prints a JSON line
// whenever the monitor changes. A change in `active_tags` is a workspace switch.
void SurfaceProbe::watchMango() {
    if (QStandardPaths::findExecutable(QStringLiteral("mmsg")).isEmpty()) return;
    QProcess query;
    query.start(QStringLiteral("mmsg"), {QStringLiteral("get"), QStringLiteral("all-monitors")});
    if (!query.waitForFinished(1500) || query.exitCode() != 0) return;
    const auto monitors = QJsonDocument::fromJson(query.readAllStandardOutput()).object().value("monitors").toArray();
    for (const auto& entry : monitors) {
        const QString name = entry.toObject().value("name").toString();
        if (name.isEmpty()) continue;
        auto* watcher = new QProcess(this);
        auto* lastTags = new QByteArray(QJsonDocument(entry.toObject().value("active_tags").toArray()).toJson(QJsonDocument::Compact));
        connect(watcher, &QProcess::readyReadStandardOutput, this, [this, watcher, lastTags] {
            while (watcher->canReadLine()) {
                const auto object = QJsonDocument::fromJson(watcher->readLine()).object();
                if (object.isEmpty()) continue;
                const auto tags = QJsonDocument(object.value("active_tags").toArray()).toJson(QJsonDocument::Compact);
                if (tags == *lastTags) continue;
                *lastTags = tags;
                emit desktopChanged();
            }
        });
        connect(watcher, &QObject::destroyed, [lastTags] { delete lastTags; });
        watcher->start(QStringLiteral("mmsg"), {QStringLiteral("watch"), QStringLiteral("monitor"), name});
    }
}
bool SurfaceProbe::isBlack(const QVariant& image) const {
    const QImage frame = image.value<QImage>();
    if (frame.isNull()) return false;
    for (int y = 0; y < frame.height(); ++y)
        for (int x = 0; x < frame.width(); ++x) {
            const QRgb pixel = frame.pixel(x, y);
            if (qRed(pixel) > 4 || qGreen(pixel) > 4 || qBlue(pixel) > 4) return false;
        }
    return true;
}
}
