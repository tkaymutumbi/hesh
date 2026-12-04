#include "cli/Cli.hpp"

#include <QCoreApplication>
#include <QDir>
#include <QElapsedTimer>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocalSocket>
#include <QProcess>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QThread>

#include <unistd.h>

#include <cstdio>

namespace Hesh {
namespace {

const QStringList kCommands = {"list", "ls", "new", "open", "rm", "reload", "start", "stop", "url", "shot",
                               "profiles", "status", "serve", "quit", "help", "--help", "-h", "version", "--version"};

// ---- Styling: colour only on a terminal, never when NO_COLOR is set. -------
bool useColour()
{
    static const bool on = isatty(STDOUT_FILENO) && qEnvironmentVariableIsEmpty("NO_COLOR");
    return on;
}
// "example.com" becomes https; local development hosts become http.
QString withScheme(const QString& address)
{
    if (address.contains(QStringLiteral("://"))) return address;
    static const QRegularExpression local(QStringLiteral("^(localhost|127\\.|0\\.0\\.0\\.0|[^/:]+\\.localhost)"));
    return (local.match(address).hasMatch() ? QStringLiteral("http://") : QStringLiteral("https://")) + address;
}
QString paint(const char* code, const QString& text)
{
    return useColour() ? QStringLiteral("\x1b[%1m%2\x1b[0m").arg(QLatin1String(code), text) : text;
}
QString bold(const QString& t) { return paint("1", t); }
QString dim(const QString& t) { return paint("2", t); }
QString green(const QString& t) { return paint("32", t); }
QString yellow(const QString& t) { return paint("33", t); }
QString red(const QString& t) { return paint("31", t); }

void out(const QString& line) { std::fputs((line + QLatin1Char('\n')).toLocal8Bit().constData(), stdout); }
void err(const QString& line) { std::fputs((line + QLatin1Char('\n')).toLocal8Bit().constData(), stderr); }
int fail(const QString& what, const QString& next = {})
{
    err(red(QStringLiteral("✖ ")) + bold(what));
    if (!next.isEmpty()) err(dim(QStringLiteral("  ") + next));
    return 1;
}
void done(const QString& what) { out(green(QStringLiteral("✔ ")) + what); }

QString controlSocketPath()
{
    // A named instance (HESH_INSTANCE) is a separate service with its own socket.
    const QString instance = qEnvironmentVariable("HESH_INSTANCE");
    return QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation) + QStringLiteral("/hesh-control")
        + (instance.isEmpty() ? QString() : QStringLiteral("-") + instance);
}

// One request, one reply. Empty object means the backend is not reachable.
QJsonObject exchange(const QJsonObject& request, int connectMs = 1500, int replyMs = 20000)
{
    QLocalSocket socket;
    socket.connectToServer(controlSocketPath());
    if (!socket.waitForConnected(connectMs)) return {};
    socket.write(QJsonDocument(request).toJson(QJsonDocument::Compact) + '\n');
    socket.waitForBytesWritten(1500);
    QByteArray reply;
    while (!reply.contains('\n') && socket.waitForReadyRead(replyMs)) reply += socket.readAll();
    return QJsonDocument::fromJson(reply).object();
}

bool startService()
{
    if (!QProcess::startDetached(QCoreApplication::applicationFilePath(), {QStringLiteral("--background")})) return false;
    QElapsedTimer waited;
    waited.start();
    while (waited.elapsed() < 20000) {
        if (!exchange({{"action", "list"}}, 300, 3000).isEmpty()) return true;
        QThread::msleep(150);
    }
    return false;
}

// Talks to the service, starting it first when it is not running.
QJsonObject call(QJsonObject request, bool& started)
{
    auto reply = exchange(request);
    if (reply.isEmpty()) {
        if (!startService()) return {};
        started = true;
        reply = exchange(request);
    }
    return reply;
}

struct Options {
    QStringList positional;
    QString profile = QStringLiteral("Pixel 7");
    QString path;
    bool yes = false;
    bool json = false;
};

Options parse(const QStringList& args)
{
    Options o;
    for (int i = 0; i < args.size(); ++i) {
        const auto& a = args.at(i);
        if ((a == "--profile" || a == "-p") && i + 1 < args.size()) o.profile = args.at(++i);
        else if ((a == "--out" || a == "-o") && i + 1 < args.size()) o.path = args.at(++i);
        else if (a == "--yes" || a == "-y") o.yes = true;
        else if (a == "--json") o.json = true;
        else o.positional << a;
    }
    return o;
}

void help()
{
    out(bold(QStringLiteral("hesh")) + dim(QStringLiteral("  floating web devices for you and your agents")));
    out(QString());
    const QList<QPair<QString, QString>> rows = {
        {"hesh list", "show devices and their status"},
        {"hesh new <name> <url> [-p <profile>]", "create a device and open its window"},
        {"hesh open <device> [url]", "open (or focus) a device window"},
        {"hesh rm <device> [-y]", "close and delete a device and its data"},
        {"hesh reload <device>", "reload the page"},
        {"hesh start|stop <device>", "start or stop a device"},
        {"hesh url <device> <url>", "change the address"},
        {"hesh shot <device> [-o file.png]", "save a screenshot of the page"},
        {"hesh profiles", "list device profiles"},
        {"hesh status | serve | quit", "service control"},
    };
    for (const auto& r : rows) out(QStringLiteral("  ") + bold(r.first.leftJustified(40)) + dim(r.second));
    out(QString());
    out(dim(QStringLiteral("  <device> is a name or an id (a unique start of either is enough). The service starts itself on demand.")));
}

QJsonArray fetchDevices(bool& started, bool& reachable, QJsonObject* whole = nullptr)
{
    const auto reply = call({{"action", "list"}}, started);
    reachable = !reply.isEmpty();
    if (whole) *whole = reply;
    return reply.value("devices").toArray();
}

// Resolves a name or id to one device id; prints a reason and returns empty on failure.
QString resolve(const QString& query, bool& started)
{
    bool reachable = false;
    const auto devices = fetchDevices(started, reachable);
    if (!reachable) { fail(QStringLiteral("Could not start the Hesh service"), QStringLiteral("Run: hesh serve")); return {}; }
    QStringList exact, partial;
    const auto q = query.toLower();
    for (const auto& v : devices) {
        const auto d = v.toObject();
        const auto id = d.value("id").toString();
        const auto name = d.value("name").toString().toLower();
        if (id == query || name == q) exact << id;
        else if (id.startsWith(query) || name.startsWith(q)) partial << id;
    }
    const auto& hits = exact.isEmpty() ? partial : exact;
    if (hits.size() == 1) return hits.first();
    if (hits.isEmpty()) fail(QStringLiteral("No device matches \"%1\"").arg(query), QStringLiteral("See: hesh list"));
    else fail(QStringLiteral("\"%1\" matches %2 devices").arg(query).arg(hits.size()), QStringLiteral("Use more of the name, or the id."));
    return {};
}

QString nameOf(const QString& id, const QJsonArray& devices)
{
    for (const auto& v : devices)
        if (v.toObject().value("id").toString() == id) return v.toObject().value("name").toString();
    return id;
}

int report(const QJsonObject& reply, const QString& success)
{
    if (reply.isEmpty()) return fail(QStringLiteral("The Hesh service did not answer"), QStringLiteral("Try: hesh status"));
    if (!reply.value("ok").toBool()) return fail(reply.value("error").toString(QStringLiteral("Something went wrong")));
    done(success);
    return 0;
}

} // namespace

bool isCliCommand(int argc, char* argv[])
{
    return argc == 1 || kCommands.contains(QString::fromLocal8Bit(argv[1]));
}

int runCli(int argc, char* argv[])
{
    QCoreApplication app(argc, argv);
    const auto args = app.arguments().mid(1);
    const auto cmd = args.value(0);
    const auto o = parse(args.mid(1));
    bool started = false;

    if (cmd.isEmpty() || cmd == "help" || cmd == "--help" || cmd == "-h") { help(); return 0; }
    if (cmd == "version" || cmd == "--version") { out(QStringLiteral("hesh ") + QStringLiteral(HESH_VERSION)); return 0; }

    if (cmd == "serve") {
        if (!exchange({{"action", "list"}}, 300, 3000).isEmpty()) { done(QStringLiteral("Service already running")); return 0; }
        return startService() ? (done(QStringLiteral("Service started")), 0) : fail(QStringLiteral("The service did not start"));
    }
    if (cmd == "status") {
        const auto reply = exchange({{"action", "list"}}, 500, 3000);
        if (reply.isEmpty()) { out(yellow(QStringLiteral("! ")) + QStringLiteral("Service not running ") + dim(QStringLiteral("(it starts when you use any command)"))); return 0; }
        done(QStringLiteral("Service running, %1 device(s)").arg(reply.value("devices").toArray().size()));
        return 0;
    }
    if (cmd == "quit") {
        if (exchange({{"action", "list"}}, 500, 3000).isEmpty()) { out(dim(QStringLiteral("Service was not running"))); return 0; }
        exchange({{"action", "quit"}});
        done(QStringLiteral("Service stopped"));
        return 0;
    }

    if (cmd == "list" || cmd == "ls" || cmd == "profiles") {
        QJsonObject whole;
        bool reachable = false;
        const auto devices = fetchDevices(started, reachable, &whole);
        if (!reachable) return fail(QStringLiteral("Could not start the Hesh service"));
        if (o.json) { out(QString::fromUtf8(QJsonDocument(whole).toJson(QJsonDocument::Compact))); return 0; }
        if (cmd == "profiles") {
            for (const auto& p : whole.value("profiles").toArray()) out(QStringLiteral("  ") + p.toVariant().toString());
            return 0;
        }
        if (devices.isEmpty()) { out(dim(QStringLiteral("No devices yet. Create one: hesh new \"My app\" https://example.com"))); return 0; }
        out(dim(QStringLiteral("  %1  %2  %3  %4").arg(QStringLiteral("ID").leftJustified(8), QStringLiteral("NAME").leftJustified(20),
                                                       QStringLiteral("PROFILE").leftJustified(12), QStringLiteral("STATUS").leftJustified(9))
                + QStringLiteral("URL")));
        for (const auto& v : devices) {
            const auto d = v.toObject();
            const auto status = d.value("status").toString();
            const auto mark = status == "Running" ? green(QStringLiteral("●")) : dim(QStringLiteral("○"));
            out(QStringLiteral("%1 %2  %3  %4  %5  %6").arg(mark, d.value("id").toString().left(8).leftJustified(8),
                bold(d.value("name").toString().left(20).leftJustified(20)), d.value("profile").toString().leftJustified(12),
                status.leftJustified(9), dim(d.value("url").toString())));
        }
        return 0;
    }

    if (cmd == "new") {
        if (o.positional.size() < 2)
            return fail(QStringLiteral("Usage: hesh new <name> <url> [-p <profile>]"));
        const auto url = withScheme(o.positional.at(1));
        const auto created = call({{"action", "create"}, {"name", o.positional.at(0)}, {"profile", o.profile}, {"url", url}}, started);
        if (created.isEmpty() || !created.value("ok").toBool())
            return report(created, {});
        const auto id = created.value("id").toString();
        exchange({{"action", "start"}, {"id", id}});
        const auto shown = exchange({{"action", "preview"}, {"id", id}});
        const int rc = report(shown, QStringLiteral("Created %1 (%2) %3").arg(bold(o.positional.at(0)), o.profile, dim(id.left(8))));
        return rc;
    }

    // Everything below needs a device.
    if (o.positional.isEmpty()) return fail(QStringLiteral("Usage: hesh %1 <device>").arg(cmd), QStringLiteral("See: hesh list"));
    const auto id = resolve(o.positional.at(0), started);
    if (id.isEmpty()) return 1;
    bool reachable = false;
    const auto devices = fetchDevices(started, reachable);
    const auto label = bold(nameOf(id, devices));

    if (cmd == "open") {
        if (o.positional.size() > 1) {
            const auto url = withScheme(o.positional.at(1));
            const auto changed = exchange({{"action", "url"}, {"id", id}, {"url", url}});
            if (!changed.value("ok").toBool()) return report(changed, {});
        }
        exchange({{"action", "start"}, {"id", id}});
        return report(exchange({{"action", "preview"}, {"id", id}}), QStringLiteral("Opened ") + label);
    }
    if (cmd == "rm") {
        if (!o.yes && !isatty(STDIN_FILENO)) return fail(QStringLiteral("Deleting %1 also wipes its cookies and logins").arg(nameOf(id, devices)), QStringLiteral("Run again with --yes to confirm."));
        if (!o.yes) {
            err(yellow(QStringLiteral("! ")) + QStringLiteral("Delete %1 and all its browser data? Type the name to confirm: ").arg(label));
            char buf[256] = {0};
            if (!std::fgets(buf, sizeof buf, stdin) || QString::fromLocal8Bit(buf).trimmed() != nameOf(id, devices)) {
                out(dim(QStringLiteral("Nothing was changed.")));
                return 1;
            }
        }
        exchange({{"action", "clear"}, {"id", id}});
        return report(exchange({{"action", "delete"}, {"id", id}}), QStringLiteral("Deleted ") + label);
    }
    if (cmd == "reload") return report(exchange({{"action", "reload"}, {"id", id}}), QStringLiteral("Reloaded ") + label);
    if (cmd == "start") return report(exchange({{"action", "start"}, {"id", id}}), QStringLiteral("Started ") + label);
    if (cmd == "stop") return report(exchange({{"action", "stop"}, {"id", id}}), QStringLiteral("Stopped ") + label);
    if (cmd == "url") {
        if (o.positional.size() < 2) return fail(QStringLiteral("Usage: hesh url <device> <url>"));
        return report(exchange({{"action", "url"}, {"id", id}, {"url", o.positional.at(1)}}), QStringLiteral("Address updated for ") + label);
    }
    if (cmd == "shot") {
        QJsonObject req{{"action", "screenshot"}, {"id", id}};
        if (!o.path.isEmpty()) req.insert("path", QFileInfo(o.path).absoluteFilePath());
        const auto reply = exchange(req, 1500, 20000);
        const auto path = reply.value("path").toString();
        return report(reply, QStringLiteral("Saved ") + (path.isEmpty() ? QStringLiteral("screenshot") : path));
    }
    return fail(QStringLiteral("Unknown command: ") + cmd, QStringLiteral("See: hesh help"));
}

} // namespace Hesh
