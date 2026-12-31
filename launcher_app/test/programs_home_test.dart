import 'dart:convert';
import 'dart:io';

import 'package:custom_apps_manager/custom_apps_manager.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:launcher_app/src/controllers/custom_apps_controller.dart';
import 'package:launcher_app/src/controllers/download_plan.dart';
import 'package:launcher_app/src/screens/app_shell.dart';
import 'package:launcher_app/src/screens/custom_apps/custom_app_form_dialog.dart';
import 'package:launcher_app/src/screens/custom_apps/custom_app_form_source.dart';
import 'package:launcher_app/src/screens/custom_apps/custom_app_store_card.dart';
import 'package:launcher_app/src/screens/custom_apps/otzaria_program_card.dart';
import 'package:launcher_app/src/screens/home/home_page.dart';
import 'package:launcher_app/src/screens/library_screen.dart';
import 'package:launcher_app/src/screens/tasks/update_here_task_view.dart';
import 'package:launcher_app/src/services/app_logger.dart';
import 'package:launcher_app/src/services/notices_seen_store.dart';
import 'package:launcher_app/src/settings/app_settings.dart';
import 'package:launcher_app/src/settings/settings_controller.dart';
import 'package:launcher_app/src/shell/app_session.dart';
import 'package:launcher_app/src/shell/home_guidance.dart';
import 'package:launcher_app/src/shell/shell_navigator.dart';
import 'package:launcher_app/src/widgets/widgets_exports.dart';
import 'package:otzaria_l10n/otzaria_l10n.dart';
import 'package:otzaria_manager/otzaria_manager.dart';

import 'test_harness.dart';
import 'test_support.dart';

CustomAppView program(String id, String name, String repo, {String? stored}) =>
    CustomAppView(
      entry: CustomAppEntry(
        descriptor: AppDescriptor(
          id: id,
          name: name,
          sourceKind: AppSourceKind.github,
          github: GithubSource(owner: 'owner', repo: repo, assetPattern: 'x'),
        ),
        installer: stored == null
            ? null
            : StoredInstaller(
                fileName: '$id.exe',
                version: stored,
                sizeBytes: 5 << 20,
                addedAt: DateTime(2026, 12),
              ),
      ),
    );

void main() {
  late Directory temp;
  late SettingsController settings;
  final t = stringsOf(AppLanguage.english).customApps;

  setUp(() async {
    temp = Directory.systemTemp.createTempSync('programs_home_test');
    await AppLogger.init(temp.path);
    settings = SettingsController(dataDir: temp.path);
    await settings.update(
      const AppSettings(personalModeAsked: true, autoCheckUpdates: false),
    );
  });

  tearDown(() async {
    settings.dispose();
    AppLogger.resetForTest();
    await deleteTempDir(temp);
  });

  Future<(AppSession, ShellNavigator)> pump(
    WidgetTester tester, {
    bool readOnly = false,
    Size size = const Size(1000, 720),
  }) async {
    useViewSize(tester, size);
    AppL10n.use(AppLanguage.english);
    addTearDown(() => AppL10n.use(AppLanguage.hebrew));
    await tester.pumpWidget(
      wrap(
        AppShell(
          dataDir: temp.path,
          settings: settings,
          runningLocator: const _NeverRunningLocator(),
          readOnly: readOnly,
          noticesStore:
              MemoryNoticesStore(seen: {NoticesSeenStore.errorReportsIntro}),
          showWindowButtons: false,
          programsHome: true,
        ),
        language: AppLanguage.english,
      ),
    );
    await tester.pump();
    final state = tester.state(find.byType(AppShell)) as dynamic;
    return (state.session as AppSession, state.navigator as ShellNavigator);
  }

  testWidgets('home lists Otzaria as one card, with an invitation to add',
      (tester) async {
    await pump(tester);
    expect(find.text(t.programsTitle), findsOneWidget);
    expect(find.byType(OtzariaProgramCard), findsOneWidget);
    expect(find.text(t.programsEmptyTitle), findsOneWidget);
    expect(find.byType(HomePage), findsNothing);

    await tester.tap(find.text(t.addButton).first);
    await tester.pump();
    expect(find.byType(CustomAppFormDialog), findsOneWidget);
  });

  testWidgets('programs sit beside Otzaria, and details lead back home',
      (tester) async {
    final (session, nav) = await pump(tester);
    session.customApps.apps = [
      program('npp', 'Notepad++', 'npp', stored: '8.7'),
      program('vlc', 'Player', 'vlc'),
    ];
    settings.notifyListeners();
    await tester.pump();
    expect(find.byType(CustomAppStoreCard), findsNWidgets(2));
    expect(find.text(t.programsEmptyTitle), findsNothing);

    await tester.tap(find.text('Notepad++'));
    await tester.pump();
    expect(nav.current, const CustomAppDetailRoute('npp'));
    nav.back();
    await tester.pump();
    expect(nav.current, const HomeRoute());
  });

  testWidgets('the Otzaria card opens its regular home, library under it',
      (tester) async {
    final (_, nav) = await pump(tester);
    await tester.tap(find.text(t.openOtzariaButton));
    await tester.pump();
    expect(nav.section, ShellSection.otzariaHome);
    expect(find.byType(HomePage), findsOneWidget);

    await nav.select(ShellSection.library);
    await tester.pump();
    expect(find.byType(LibraryScreen), findsOneWidget);
    await tester
        .tap(find.byTooltip(stringsOf(AppLanguage.english).shell.backTooltip));
    await tester.pump();
    expect(nav.section, ShellSection.otzariaHome);
  });

  testWidgets('hiding an Otzaria update leads to its home, not the list',
      (tester) async {
    final (session, nav) = await pump(tester);
    session.tasks.startUpdateHere(const [GuidanceItem.library]);
    await tester.pump();
    final view =
        tester.widget<UpdateHereTaskView>(find.byType(UpdateHereTaskView));
    view.actions.onHide!();
    await tester.pump();
    expect(nav.section, ShellSection.otzariaHome);
  });

  testWidgets('a waiting Otzaria download result shows on its card',
      (tester) async {
    final (session, _) = await pump(tester);
    expect(find.text(t.otzariaTaskChip), findsNothing);
    session.tasks
      ..downloadRunning(const [MirrorComponent.plugins])
      ..hideDownload()
      ..startUpdateHere(const [GuidanceItem.library])
      ..downloadDone()
      ..updateDone()
      ..leaveTask();
    await tester.pump();
    expect(find.text(t.otzariaTaskChip), findsOneWidget);
  });

  testWidgets('settings offer no update of the updater itself', (tester) async {
    final (_, nav) = await pump(tester, size: const Size(1000, 4000));
    await nav.select(ShellSection.settings);
    await tester.pump();
    final about = tester.widget<AppRow>(
      find.byKey(const ValueKey('settings.about'), skipOffstage: false),
    );
    expect(about.onTap, isNull);
    expect(about.subtitle, isNull);
  });

  testWidgets('a read-only drive offers neither adding nor downloading',
      (tester) async {
    await pump(tester, readOnly: true);
    expect(find.text(t.addButton), findsNothing);
    expect(find.text(t.downloadAllButton), findsNothing);
    expect(find.byType(OtzariaProgramCard), findsOneWidget);
  });

  testWidgets('a pasted link preselects the Windows installer', (tester) async {
    final controller = CustomAppsController(
      mirrorRootDir: temp.path,
      manager: CustomAppsManager(
        resolveMirrorDir: () async => temp.path,
        readVersion: (_) => null,
        githubClient: GithubAppClient(
          httpClient: MockClient(
            (_) async => http.Response(
              jsonEncode([
                {
                  'tag_name': 'v2.0',
                  'assets': [
                    for (final name in ['app-arm64.exe', 'app-setup-x64.exe'])
                      {
                        'name': name,
                        'browser_download_url': 'https://example.test/$name',
                        'size': 1,
                      },
                  ],
                },
              ]),
              200,
            ),
          ),
        ),
      ),
    );
    addTearDown(controller.dispose);
    await pumpScreen(
      tester,
      Material(child: CustomAppFormDialog(controller: controller)),
      language: AppLanguage.english,
    );
    CustomAppGithubSection section() =>
        tester.widget(find.byType(CustomAppGithubSection));
    section().urlController.text = 'https://github.com/owner/app';
    await tester.runAsync(() async {
      section().onFetch();
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();
    expect(section().selectedAsset?.name, 'app-setup-x64.exe');
  }, skip: !programsEdition);

  testWidgets('fits the smallest window', (tester) async {
    await pump(tester, size: const Size(760, 560));
    expect(tester.takeException(), isNull);
  });
}

class _NeverRunningLocator extends RunningOtzariaLocator {
  const _NeverRunningLocator();

  @override
  Future<RunningOtzariaProbe> probe() async =>
      (isRunning: false, launchPath: null);
}
