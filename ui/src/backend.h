// Lit les états JSON du moteur et lance ses commandes, pour l'interface QML
// et l'icône du tray.
#pragma once

#include <QDateTime>
#include <QHash>
#include <QProcess>
#include <QObject>
#include <QString>
#include <QSysInfo>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

#include <functional>

class Backend : public QObject {
  Q_OBJECT
  // Exécution en cours ou dernière (run.json), avec « active ».
  Q_PROPERTY(QVariantMap run READ run NOTIFY runChanged)
  // Avancement de la construction en cours pendant une exécution.
  Q_PROPERTY(QVariantMap build READ build NOTIFY runChanged)
  // Mise à jour des Flatpaks lancée seule (flatpak.json), avec « active ».
  Q_PROPERTY(QVariantMap flatpakRun READ flatpakRun NOTIFY flatpakRunChanged)
  Q_PROPERTY(QString log READ log NOTIFY logChanged)
  // Journal du service de préparation (journalctl), lu à la demande.
  Q_PROPERTY(QString prebuildLog READ prebuildLog NOTIFY prebuildLogChanged)
  // Préparation en arrière-plan : avancement (vide si elle ne tourne pas),
  // résultat de la dernière.
  Q_PROPERTY(bool prebuildActive READ prebuildActive NOTIFY prebuildChanged)
  Q_PROPERTY(QVariantMap prebuild READ prebuild NOTIFY prebuildChanged)
  Q_PROPERTY(QVariantMap prebuildResult READ prebuildResult NOTIFY prebuildChanged)
  Q_PROPERTY(QVariantMap pending READ pending NOTIFY pendingChanged)
  // Entrées dont un workflow lancé d'ici n'est pas fini.
  Q_PROPERTY(QStringList followed READ followed NOTIFY followedChanged)
  // Entrées du flake sur lesquelles une action est en cours, du clic jusqu'à
  // l'état final (« * » : toutes) : leur état affiché n'est pas à jour.
  Q_PROPERTY(QStringList busy READ busy NOTIFY busyChanged)
  // Entrée occupée qui change d'état : true, en cours d'adoption ; false,
  // adoption en cours d'annulation (la carte l'affiche dès le clic).
  Q_PROPERTY(QVariantMap adopting READ adopting NOTIFY busyChanged)
  Q_PROPERTY(bool pendingBusy READ pendingBusy NOTIFY pendingChanged)
  // Vérification en cours de type rapide (git seulement, moins d'une seconde).
  Q_PROPERTY(bool pendingQuick READ pendingQuick NOTIFY pendingChanged)
  // Partie vérifiée en ce moment : all, system, home, flake, flatpak.
  Q_PROPERTY(QString pendingPart READ pendingPart NOTIFY pendingChanged)
  // Vérifications en cours, en même temps : quick, all, system, home,
  // config, flake, flatpak.
  Q_PROPERTY(QStringList pendingParts READ pendingParts NOTIFY pendingChanged)
  // Étapes des dernières recherches (sortie d'erreur du moteur), en direct :
  // toutes à la suite (Journal), et une par recherche (bandeaux).
  Q_PROPERTY(QString checkLog READ checkLog NOTIFY checkLogChanged)
  Q_PROPERTY(QVariantMap checkLogs READ checkLogs NOTIFY checkLogChanged)
  // Flatpaks en pause (unité gelée par systemd).
  Q_PROPERTY(bool flatpakPaused READ flatpakPaused NOTIFY flatpakRunChanged)
  Q_PROPERTY(int pendingCount READ pendingCount NOTIFY pendingChanged)
  Q_PROPERTY(QVariantList history READ history NOTIFY historyChanged)
  Q_PROPERTY(QVariantMap generations READ generations NOTIFY generationsChanged)
  Q_PROPERTY(QString news READ news NOTIFY generationsChanged)
  // Résumé d'une ligne et part du travail faite (-1 : inconnue), communs
  // à la fenêtre et au tray.
  Q_PROPERTY(QString summary READ summary NOTIFY summaryChanged)
  Q_PROPERTY(double progress READ progress NOTIFY summaryChanged)
  // Texte de l'action en cours, construit par la fenêtre (le même que son
  // bandeau) ; le tray le reprend.
  Q_PROPERTY(QString activeLabel READ activeLabel WRITE setActiveLabel NOTIFY summaryChanged)
  Q_PROPERTY(QString title READ title CONSTANT)
  // Nom de cette machine.
  Q_PROPERTY(QString host READ host CONSTANT)
  // Réglages effectifs de la routine (config.json, puis settings.json).
  Q_PROPERTY(QVariantMap routine READ routine NOTIFY routineChanged)
  // Versions encore disponibles sur le dépôt, par ref Flatpak :
  // { ref: { commits: [...], error: bool } } ; absente avant la première
  // réponse.
  Q_PROPERTY(QVariantMap flatpakAvailable READ flatpakAvailable NOTIFY flatpakAvailableChanged)

 public:
  explicit Backend(QObject *parent = nullptr);

  QVariantMap run() const { return m_run; }
  QVariantMap build() const { return m_build; }
  QVariantMap flatpakRun() const { return m_flatpakRun; }
  QString log() const { return m_log; }
  QString prebuildLog() const { return m_prebuildLog; }
  bool prebuildActive() const { return !m_prebuild.isEmpty(); }
  QVariantMap prebuild() const { return m_prebuild; }
  QVariantMap prebuildResult() const { return m_prebuildResult; }
  QVariantMap pending() const { return m_pending; }
  QString host() const { return QSysInfo::machineHostName(); }
  QStringList followed() const { return m_followed.keys(); }
  QStringList busy() const { return m_busy; }
  QVariantMap adopting() const { return m_adopting; }
  bool pendingBusy() const { return !m_pendingParts.isEmpty(); }
  // Seulement des vérifications rapides en cours.
  bool pendingQuick() const { return m_pendingParts == QStringList{"quick"}; }
  // Première vérification en cours autre que la rapide.
  QString pendingPart() const {
    for (const QString &p : m_pendingParts)
      if (p != "quick") return p;
    return {};
  }
  QStringList pendingParts() const { return m_pendingParts; }
  QString checkLog() const;
  QVariantMap checkLogs() const { return m_checkLogs; }
  bool flatpakPaused() const { return m_flatpakPaused; }
  int pendingCount() const;
  QVariantList history() const { return m_history; }
  QVariantMap generations() const { return m_generations; }
  QString news() const { return m_news; }
  QString summary() const { return m_summary; }
  double progress() const { return m_progress; }
  QString activeLabel() const { return m_activeLabel; }
  void setActiveLabel(const QString &l) {
    if (l == m_activeLabel) return;
    m_activeLabel = l;
    updateSummary();
  }
  // Dernière ligne non vide du journal de l'action en cours ("" si inconnue).
  QString lastLine() const;
  QString title() const;
  bool runActive() const { return m_run.value("active").toBool(); }
  bool updateReady() const;
  QVariantMap routine() const { return m_routine; }
  QVariantMap flatpakAvailable() const { return m_flatpakAvailable; }

  Q_INVOKABLE void startUpdate(const QStringList &targets);
  Q_INVOKABLE void checkUpdates();
  // Flatpaks seuls, dans leur propre unité : possible pendant une exécution.
  // refs vide : toutes ; sinon ces applications seulement.
  Q_INVOKABLE void startFlatpakUpdate(const QStringList &refs = {});
  // Arrêt, pause et reprise des Flatpaks (unité <nom>-flatpak).
  Q_INVOKABLE void stopFlatpak();
  Q_INVOKABLE void pauseFlatpak(bool paused);
  // Arrêt d'une recherche en cours (all, system, home, config, flake, flatpak).
  Q_INVOKABLE void stopCheck(const QString &part);
  // nix flake update <entrée> (commit de flake.lock), dans l'unité de mise à jour.
  Q_INVOKABLE void updateInput(const QString &name);
  // Une entrée ramenée à sa révision précédente (à installer).
  // install : bascule dans la foulée (système et Home Manager).
  Q_INVOKABLE void rollbackInput(const QString &name, bool install);
  Q_INVOKABLE void runWorkflow(const QString &name, const QString &owner, const QString &repo, const QString &file);
  Q_INVOKABLE void refreshWorkflow(const QString &name);
  Q_INVOKABLE void refreshInput(const QString &name);
  // Annule les adoptions pas encore installées (flake.lock committé) :
  // toutes, ou une seule entrée.
  Q_INVOKABLE void unadopt(const QString &name = {});
  // git add de fichiers non suivis du flake (vide : tous).
  Q_INVOKABLE void gitAdd(const QStringList &paths = {});
  Q_INVOKABLE void refreshRoutine();
  Q_INVOKABLE void checkFlatpakHistory(const QString &ref);
  Q_INVOKABLE void saveRoutine(const QVariantMap &routine);
  Q_INVOKABLE void resetRoutine();
  Q_INVOKABLE void stopRun();
  // Préparation : Nix et Flatpak, ou seulement l'une (--nix, --flatpak).
  Q_INVOKABLE void startPrebuild(const QStringList &args = {});
  Q_INVOKABLE void stopPrebuild();
  // Pleine vitesse (true) ou retour en priorité minimale (false).
  Q_INVOKABLE void boostPrebuild(bool boost = true);
  // Pause / reprise de la construction (gel de l'unité).
  Q_INVOKABLE void pausePrebuild(bool paused);
  Q_INVOKABLE void openPrebuildJournal();
  Q_INVOKABLE void refreshPrebuildLog();
  // quick : git seulement (démarrage, ouverture, toutes les 5 minutes).
  Q_INVOKABLE void refreshPending(bool quick = false);
  // Une partie : system, home, config, flake, flatpak, ou all (config, flake
  // et flatpak, décomposé) ; une recherche déjà en cours n'est pas relancée.
  Q_INVOKABLE void refreshPart(const QString &part);
  Q_INVOKABLE void refreshGenerations();
  Q_INVOKABLE void rollbackSystem(int generation);
  Q_INVOKABLE void rollbackHome(int generation);
  Q_INVOKABLE QString readLog(const QString &path) const;
  Q_INVOKABLE QString formatTime(double secs) const;
  Q_INVOKABLE QString formatBytes(double bytes) const;

 signals:
  void followedChanged();
  void busyChanged();
  void runChanged();
  void flatpakRunChanged();
  void checkLogChanged();
  void logChanged();
  void prebuildLogChanged();
  void prebuildChanged();
  void pendingChanged();
  void historyChanged();
  void generationsChanged();
  void summaryChanged();
  void routineChanged();
  void flatpakAvailableChanged();
  // Erreur à montrer (réglages refusés…).
  void error(const QString &message);
  // Une exécution vient d'être lancée depuis l'interface.
  void runStarted();

 private:
  // Lance une exécution par la ligne de commande (install, rollback).
  void startRun(const QStringList &args);
  void holdAdoption(const QStringList &names);
  void poll();
  void readRun();
  void readFlatpakRun();
  void readLogTail();
  void readPrebuild();
  void readPending();
  void readHistory();
  void updateSummary();
  void engine(const QStringList &args) const;
  void notify(const QString &icon, const QString &title, const QString &body) const;

  QString m_state, m_engine;
  // Entrée → heure du lancement, et relecture de ces entrées.
  QHash<QString, QDateTime> m_followed;
  QTimer m_followTimer;
  void followStep();
  QTimer m_timer;
  QVariantMap m_routine;
  QVariantMap m_flatpakAvailable;
  QStringList m_watched;
  // Occupées ; parmi elles, celles qui attendent la fin d'une exécution,
  // puis celles dont l'action est finie et qui attendent la relecture de
  // l'état (rapide) : lancée après elle, d'où m_releasing.
  QStringList m_busy, m_awaitingRun, m_settled, m_releasing;
  QVariantMap m_adopting;
  bool m_quickAgain = false;
  void hold(const QString &name);
  void settle(const QString &name);
  QString m_configStamp;
  QTimer m_configTimer;
  QString configStamp() const;
  void runPending(const QStringList &args);
  void runEngine(const QStringList &args, std::function<void(int, const QByteArray &)> done);
  QVariantMap m_flatpakRun;
  QVariantMap m_run, m_build, m_prebuild, m_prebuildResult, m_pending, m_generations;
  QVariantList m_history;
  QString m_prebuildLog;
  bool m_prebuildLogBusy = false;
  QString m_log, m_logPath, m_news, m_summary, m_activeLabel;
  qint64 m_logPos = 0;
  double m_progress = -1;
  QStringList m_pendingParts;
  QVariantMap m_checkLogs; // clé de la recherche → ses étapes
  bool m_flatpakPaused = false;
  QHash<QString, QProcess *> m_checkProcs;
  QDateTime m_pendingMtime, m_flatpaksMtime, m_historyMtime;
  qint64 m_prebuildSince = 0;
};
