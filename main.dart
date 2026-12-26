import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// আপনার বিকাশ নম্বর GitHub secret থেকে আসে
const payNumber = String.fromEnvironment('BKASH_NUMBER');
SupabaseClient get db => Supabase.instance.client;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(
      url: const String.fromEnvironment('SUPABASE_URL'),
      anonKey: const String.fromEnvironment('SUPABASE_ANON_KEY'));
  runApp(MaterialApp(
      title: 'LoadBack BD',
      theme: ThemeData(colorSchemeSeed: const Color(0xFF0B2545)),
      home: StreamBuilder(
          stream: db.auth.onAuthStateChange,
          builder: (_, __) => db.auth.currentSession == null ? const Login() : const Wallet())));
}

void say(BuildContext c, Object m) {
  if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('$m')));
}

Widget field(TextEditingController c, String label) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: TextField(controller: c, decoration: InputDecoration(labelText: label, border: const OutlineInputBorder())));

class Login extends StatefulWidget {
  const Login({super.key});
  @override
  State<Login> createState() => _Login();
}

class _Login extends State<Login> {
  final phone = TextEditingController(), otp = TextEditingController();
  bool sent = false;

  Future<void> go() async {
    final p = '+88${phone.text.trim()}';
    try {
      if (!sent) {
        await db.auth.signInWithOtp(phone: p);
        setState(() => sent = true);
      } else {
        await db.auth.verifyOTP(phone: p, token: otp.text.trim(), type: OtpType.sms);
      }
    } catch (e) {
      if (mounted) say(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('LoadBack BD')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        field(phone, 'মোবাইল নম্বর (01XXXXXXXXX)'),
        if (sent) field(otp, 'OTP কোড'),
        FilledButton(onPressed: go, child: Text(sent ? 'যাচাই করুন' : 'OTP পাঠান')),
      ]));
}

class Wallet extends StatefulWidget {
  const Wallet({super.key});
  @override
  State<Wallet> createState() => _Wallet();
}

class _Wallet extends State<Wallet> {
  final a = TextEditingController(), b = TextEditingController(), c = TextEditingController();
  int? balance;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final w = await db.from('driver_wallets').select().maybeSingle();
      if (mounted) setState(() { balance = w?['balance_poisha'] as int?; loading = false; });
    } catch (e) {
      if (mounted) say(context, e);
    }
  }

  Future<void> call(String fn, Map<String, dynamic> params) async {
    try {
      await db.rpc(fn, params: params);
      a.clear(); b.clear(); c.clear();
      if (mounted) say(context, 'জমা হয়েছে');
      await load();
    } catch (e) {
      if (mounted) say(context, e);
    }
  }

  int poisha(String s) => ((num.tryParse(s.trim()) ?? 0) * 100).round();

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('ড্রাইভার ওয়ালেট'), actions: [
        IconButton(onPressed: load, icon: const Icon(Icons.refresh)),
        IconButton(onPressed: () => db.auth.signOut(), icon: const Icon(Icons.logout)),
      ]),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        if (loading)
          const Center(child: CircularProgressIndicator())
        else if (balance == null) ...[
          const Text('ড্রাইভার নিবন্ধন'),
          field(a, 'নাম'), field(b, 'NID নম্বর'), field(c, 'লাইসেন্স নম্বর'),
          FilledButton(
              onPressed: () => call('register_driver', {'p_name': a.text, 'p_nid': b.text, 'p_licence': c.text}),
              child: const Text('নিবন্ধন করুন')),
        ] else ...[
          Text('ব্যালেন্স: ৳${(balance! / 100).toStringAsFixed(2)}',
              style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 20),
          const Text('টাকা জমা: $payNumber নম্বরে বিকাশ করে TrxID দিন'),
          field(a, 'টাকার পরিমাণ'), field(b, 'TrxID'),
          FilledButton(
              onPressed: () => call('request_deposit', {'p_amount': poisha(a.text), 'p_trx': b.text}),
              child: const Text('জমার অনুরোধ')),
          const Divider(height: 40),
          const Text('বিকাশে টাকা উত্তোলন (উপরে পরিমাণ লিখুন)'),
          field(c, 'আপনার বিকাশ নম্বর'),
          OutlinedButton(
              onPressed: () => call('request_withdrawal', {'p_amount': poisha(a.text), 'p_bkash': c.text.trim()}),
              child: const Text('উত্তোলনের অনুরোধ')),
        ]
      ]));
}
