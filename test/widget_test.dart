import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mtaa/main.dart';

void main() {
  testWidgets('Welcome screen displays login and registration entry', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: AuthPage(onSignedIn: _noop)),
    );
    expect(find.text('Welcome to MTAA'), findsOneWidget);
    expect(find.text('Email address'), findsOneWidget);
    expect(find.text('Continue'), findsOneWidget);
  });

  testWidgets('Registration form asks for name, phone and email', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: AuthPage(onSignedIn: _noop)),
    );
    await tester.tap(find.text('New to MTAA? Create account'));
    await tester.pumpAndSettle();
    expect(find.text('Join MTAA'), findsOneWidget);
    expect(find.text('Full name'), findsOneWidget);
    expect(find.text('Phone number'), findsOneWidget);
    expect(find.text('Email address'), findsOneWidget);
  });

  testWidgets('Login and registration screens do not display the MTAA logo', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: AuthPage(onSignedIn: _noop)),
    );
    expect(find.byIcon(Icons.forum_rounded), findsNothing);
    await tester.tap(find.text('New to MTAA? Create account'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.forum_rounded), findsNothing);
  });
}

void _noop() {}
