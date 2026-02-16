import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert'; // Required for saving data

void main() {
  runApp(const RiskCalculatorApp());
}

// ================= APP ROOT =================
class RiskCalculatorApp extends StatefulWidget {
  const RiskCalculatorApp({super.key});

  @override
  State<RiskCalculatorApp> createState() => _RiskCalculatorAppState();
}

class _RiskCalculatorAppState extends State<RiskCalculatorApp> {
  bool _isDarkMode = false;

  void _onThemeChanged(bool value) {
    setState(() {
      _isDarkMode = value;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Trade Planner Pro',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF00897B),
          brightness: Brightness.light,
          secondary: const Color(0xFF4DB6AC),
        ),
        appBarTheme: const AppBarTheme(
          centerTitle: true,
          titleTextStyle: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 20,
            color: Colors.black87,
          ),
          iconTheme: IconThemeData(color: Colors.black87),
        ),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF00897B),
          brightness: Brightness.dark,
          secondary: const Color(0xFF4DB6AC),
        ),
        appBarTheme: const AppBarTheme(
          centerTitle: true,
        ),
      ),
      themeMode: _isDarkMode ? ThemeMode.dark : ThemeMode.light,
      home: CalculatorScreen(
        isDarkMode: _isDarkMode,
        onThemeChanged: _onThemeChanged,
      ),
    );
  }
}

// ================= TRADE MODEL (For History) =================
class TradeModel {
  final String date;
  final String type; // LONG or SHORT
  final int qty;
  final double entry;
  final double target;
  final double riskAmount;
  final double profitAmount;

  TradeModel({
    required this.date,
    required this.type,
    required this.qty,
    required this.entry,
    required this.target,
    required this.riskAmount,
    required this.profitAmount,
  });

  // Convert to Text to save in phone
  Map<String, dynamic> toJson() => {
    'date': date,
    'type': type,
    'qty': qty,
    'entry': entry,
    'target': target,
    'riskAmount': riskAmount,
    'profitAmount': profitAmount,
  };

  // Convert from Text back to App
  factory TradeModel.fromJson(Map<String, dynamic> json) => TradeModel(
    date: json['date'],
    type: json['type'],
    qty: json['qty'],
    entry: json['entry'],
    target: json['target'],
    riskAmount: json['riskAmount'],
    profitAmount: json['profitAmount'],
  );
}

// ================= HOME SCREEN =================
class CalculatorScreen extends StatefulWidget {
  final bool isDarkMode;
  final ValueChanged<bool> onThemeChanged;

  const CalculatorScreen({
    super.key,
    required this.isDarkMode,
    required this.onThemeChanged,
  });

  @override
  State<CalculatorScreen> createState() => _CalculatorScreenState();
}

class _CalculatorScreenState extends State<CalculatorScreen> {
  // Controllers
  final _capitalController = TextEditingController();
  final _riskController = TextEditingController(text: '1.0');
  final _entryController = TextEditingController();
  final _slController = TextEditingController();
  // New: Controller for Reward Ratio (default 1:2)
  final _rrController = TextEditingController(text: '2.0');

  // Calculation Results
  int _quantity = 0;
  double _totalRiskAmount = 0.0;
  double _profitAmount = 0.0; // Profit in Rupees
  double _capitalRequired = 0.0;
  String _riskFeedback = "";
  double _targetPrice = 0.0;
  String _tradeDirectionStr = "";
  bool _isLong = true;

  // ADD THIS LINE:
  bool _isIntraday = false; // Toggle for 5x Margin

  // Toggle for Risk Mode
  bool _isRiskInPercentage = true;

  @override
  void dispose() {
    _capitalController.dispose();
    _riskController.dispose();
    _entryController.dispose();
    _slController.dispose();
    _rrController.dispose();
    super.dispose();
  }

  // --- LOGIC ---
  void _calculatePosition() {
    FocusScope.of(context).unfocus();

    final double capital = double.tryParse(_capitalController.text) ?? 0.0;
    final double riskInput = double.tryParse(_riskController.text) ?? 0.0;
    final double entry = double.tryParse(_entryController.text) ?? 0.0;
    final double sl = double.tryParse(_slController.text) ?? 0.0;
    final double rrRatio = double.tryParse(_rrController.text) ?? 2.0;

    if (entry <= 0 || sl <= 0 || entry == sl) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter valid Entry and SL.')),
      );
      return;
    }

    setState(() {
      // 1. Determine Direction
      double riskPerShare;
      if (entry > sl) {
        _isLong = true;
        _tradeDirectionStr = "LONG (Buy)";
        riskPerShare = entry - sl;
      } else {
        _isLong = false;
        _tradeDirectionStr = "SHORT (Sell)";
        riskPerShare = sl - entry;
      }

      // 2. Total Risk Amount
      if (_isRiskInPercentage) {
        _totalRiskAmount = capital * (riskInput / 100);
      } else {
        _totalRiskAmount = riskInput;
      }

      // 3. Quantity
      _quantity = (_totalRiskAmount / riskPerShare).floor();

      // NEW LOGIC: Check for Intraday 5x
      double actualValue = _quantity * entry;
      if (_isIntraday) {
        _capitalRequired = actualValue / 5; // 5x Leverage
      } else {
        _capitalRequired = actualValue; // Full Cash (Delivery)
      }

      // 4. Target & Profit (Rupees)
      double rewardPerShare = riskPerShare * rrRatio;

      if (_isLong) {
        _targetPrice = entry + rewardPerShare;
      } else {
        _targetPrice = entry - rewardPerShare;
      }

      // New: Calculate Profit Amount in Rupees
      _profitAmount = _quantity * rewardPerShare;

      // 5. Feedback
      if (capital > 0 && _capitalRequired > capital) {
        _riskFeedback = "⚠️ Insufficient Capital (Margin Needed)";
      } else {
        _riskFeedback = "✅ Trade Executable";
      }
    });
  }

  // --- SAVE LOGIC ---
  Future<void> _saveTrade() async {
    if (_quantity == 0) return;

    final prefs = await SharedPreferences.getInstance();
    List<String> historyList = prefs.getStringList('trade_history') ?? [];

    final formattedDate = DateFormat('dd MMM yyyy').format(DateTime.now());
    final newTrade = TradeModel(
      date: formattedDate,
      type: _tradeDirectionStr,
      qty: _quantity,
      entry: double.parse(_entryController.text),
      target: _targetPrice,
      riskAmount: _totalRiskAmount,
      profitAmount: _profitAmount,
    );

    historyList.insert(0, jsonEncode(newTrade.toJson()));
    await prefs.setStringList('trade_history', historyList);

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Trade Saved to History!'),
        backgroundColor: Colors.green,
      ),
    );
  }

  // --- DRAWER (Your Affiliate Links) ---
  Widget _buildDrawer() {
    return Drawer(
      child: Column(
        children: [
          UserAccountsDrawerHeader(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primary,
            ),
            accountName: const Text(
              "Proof & Profit",
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            ),
            accountEmail: const Text("Logic over Luck. Data over Drama."),
            currentAccountPicture: CircleAvatar(
              backgroundColor: Colors.white,
              child: Text(
                "P&P",
                style: TextStyle(
                  fontSize: 24,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.show_chart, color: Colors.green),
            title: const Text("Best Broker (Zerodha)"),
            subtitle: const Text("Open Demat Account"),
            trailing: const Icon(Icons.arrow_forward_ios, size: 14),
            onTap: () async {
              final Uri url = Uri.parse(
                'https://zerodha.com/?c=CUG658&s=CONSOLE',
              );
              if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
                // handle error
              }
            },
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.trending_up, color: Colors.green),
            title: const Text("Best Broker (Groww)"),
            subtitle: const Text("Open Demat Account"),
            trailing: const Icon(Icons.arrow_forward_ios, size: 14),
            onTap: () async {
              final Uri url = Uri.parse(
                'https://groww.in/?af_sub1=onkar58067486&source_caller=sdk&pid=af_app_invites&shortlink=psqwxbfa&af_sub2=referral&utm_medium=referral&af_referrer_customer_id=31f211c1-f874-402a-86dc-6ca142fdad01&af_channel=app&af_siteid=com.nextbillion.groww&c=onkar58067486&af_referrer_uid=1755869820636-265126433187331035',
              );
              if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
                // handle error
              }
            },
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.video_library, color: Colors.red),
            title: const Text("Watch Trading Tutorials"),
            onTap: () async {
              final Uri url = Uri.parse(
                'https://www.youtube.com/@ProofNProfit',
              );
              if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
                // handle error
              }
            },
          ),
          const Spacer(),
          const Divider(height: 1),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      widget.isDarkMode ? Icons.dark_mode : Icons.light_mode,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Text(widget.isDarkMode ? "Dark" : "Light"),
                    const SizedBox(width: 8),
                    Switch(
                      value: widget.isDarkMode,
                      onChanged: widget.onThemeChanged,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      appBar: AppBar(
        title: const Text("Trade Risk Planner"),
        backgroundColor: Theme.of(context).colorScheme.surface,
        elevation: 0,
        actions: [
          // HISTORY BUTTON
          IconButton(
            icon: const Icon(Icons.history, size: 28),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const HistoryScreen()),
              );
            },
            tooltip: "View History",
          ),
        ],
      ),
      drawer: _buildDrawer(),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildSectionTitle("Inputs"),
            const SizedBox(height: 15),

            _buildInputField(
              controller: _capitalController,
              label: "Total Capital (₹)",
              icon: Icons.account_balance_wallet_outlined,
            ),
            const SizedBox(height: 12),

            // RISK TOGGLE
            Container(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(8.0),
                    child: Row(
                      children: [
                        Expanded(
                          child: _buildRiskToggleOption("Percentage (%)", true),
                        ),
                        Expanded(
                          child: _buildRiskToggleOption(
                            "Flat Amount (₹)",
                            false,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  _buildInputField(
                    controller: _riskController,
                    label: _isRiskInPercentage
                        ? "Risk per Trade (%)"
                        : "Risk per Trade (₹)",
                    icon: _isRiskInPercentage
                        ? Icons.pie_chart_outline
                        : Icons.currency_rupee,
                    hasBorder: false,
                  ),
                ],
              ),
            ),

            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _buildInputField(
                    controller: _entryController,
                    label: "Entry Price",
                    icon: Icons.login,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _buildInputField(
                    controller: _slController,
                    label: "Stop Loss",
                    icon: Icons.cancel_outlined,
                    isSL: true,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _buildInputField(
              controller: _rrController,
              label: "Risk Reward Ratio (Default 1:2)",
              icon: Icons.balance,
            ),

            const SizedBox(height: 30),

            const SizedBox(height: 10),

            // --- NEW: INTRADAY TOGGLE ---
            Container(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _isIntraday
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
              child: SwitchListTile(
                title: const Text(
                  "Intraday Trade (5x Margin)",
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                ),
                subtitle: const Text(
                  "Reduces Capital Required",
                  style: TextStyle(fontSize: 12),
                ),
                value: _isIntraday,
                activeColor: Theme.of(context).colorScheme.primary,
                onChanged: (val) {
                  setState(() {
                    _isIntraday = val;
                  });
                },
              ),
            ),

            // BUTTONS
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: _calculatePosition,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      "PLAN TRADE",
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 1,
                  child: OutlinedButton(
                    onPressed: _quantity > 0
                        ? _saveTrade
                        : null, // Only enable if calculated
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text("SAVE"),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 30),

            if (_quantity > 0) ...[
              _buildSectionTitle("The Plan"),
              const SizedBox(height: 15),
              Container(
                padding: const EdgeInsets.all(24.0),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Theme.of(context).shadowColor.withValues(alpha: 0.2),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    Text(
                      "Quantity to Trade",
                      style: TextStyle(
                        fontSize: 14,
                        color: Theme.of(
                          context,
                        ).colorScheme.onPrimaryContainer.withOpacity(0.8),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      "$_quantity Qty",
                      style: const TextStyle(
                        fontSize: 36,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: _isLong ? Colors.green[100] : Colors.red[100],
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        _tradeDirectionStr,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: _isLong ? Colors.green[800] : Colors.red[800],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                ),
                child: Column(
                  children: [
                    _buildResultRow(
                      label: "Target Price:",
                      value: "₹${_targetPrice.toStringAsFixed(2)}",
                      isHighlighted: true,
                    ),
                    const Divider(height: 20),
                    // NEW: Profit in Rupees
                    _buildResultRow(
                      label: "Potential Profit:",
                      value: "+₹${_profitAmount.toStringAsFixed(0)}",
                      color: Colors.green,
                    ),
                    const SizedBox(height: 10),
                    _buildResultRow(
                      label: "Max Risk:",
                      value: "-₹${_totalRiskAmount.toStringAsFixed(0)}",
                      color: Colors.red,
                    ),
                    const SizedBox(height: 10),
                    _buildResultRow(
                      label: "Capital Req:",
                      value: "₹${_capitalRequired.toStringAsFixed(0)}",
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _riskFeedback,
                      style: TextStyle(
                        color: _riskFeedback.contains("⚠️")
                            ? Colors.red
                            : Colors.green,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // Helper Widgets
  Widget _buildRiskToggleOption(String title, bool isPercentage) {
    bool isSelected = _isRiskInPercentage == isPercentage;
    return GestureDetector(
      onTap: () {
        setState(() {
          _isRiskInPercentage = isPercentage;
          if (isPercentage)
            _riskController.text = "1.0";
          else
            _riskController.text = "500";
        });
      },
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: isSelected
              ? Theme.of(context).colorScheme.primary.withOpacity(0.1)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Center(
          child: Text(
            title,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: isSelected
                  ? Theme.of(context).colorScheme.primary
                  : Colors.grey[600],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Text(
      title,
      style: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w800,
        color: Theme.of(context).colorScheme.onSurface,
      ),
    );
  }

  Widget _buildInputField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    bool isSL = false,
    bool hasBorder = true,
  }) {
    return TextField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'^\d+\.?\d*')),
      ],
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(
          icon,
          color: isSL ? Colors.red[300] : Theme.of(context).colorScheme.primary,
        ),
        filled: true,
        fillColor: Theme.of(context).colorScheme.surfaceContainerLow,
        enabledBorder: hasBorder
            ? OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              )
            : InputBorder.none,
        focusedBorder: hasBorder
            ? OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: Theme.of(context).colorScheme.primary,
                  width: 2,
                ),
              )
            : InputBorder.none,
      ),
    );
  }

  Widget _buildResultRow({
    required String label,
    required String value,
    bool isHighlighted = false,
    Color? color,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 15,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontWeight: isHighlighted ? FontWeight.bold : FontWeight.normal,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color:
                color ??
                (isHighlighted
                    ? Theme.of(context).colorScheme.primary
                    : Theme.of(context).colorScheme.onSurface),
          ),
        ),
      ],
    );
  }
}

// ================= HISTORY SCREEN =================
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<TradeModel> history = [];

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final List<String> list = prefs.getStringList('trade_history') ?? [];
    setState(() {
      history = list
          .map((item) => TradeModel.fromJson(jsonDecode(item)))
          .toList();
    });
  }

  Future<void> _clearHistory() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('trade_history');
    setState(() {
      history = [];
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Trade History"),
        actions: [
          IconButton(
            onPressed: _clearHistory,
            icon: const Icon(Icons.delete_forever),
          ),
        ],
      ),
      body: history.isEmpty
          ? const Center(child: Text("No trades saved yet."))
          : ListView.builder(
              padding: const EdgeInsets.all(10),
              itemCount: history.length,
              itemBuilder: (context, index) {
                final trade = history[index];
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: trade.type.contains("LONG")
                          ? Colors.green[100]
                          : Colors.red[100],
                      child: Icon(
                        trade.type.contains("LONG")
                            ? Icons.arrow_upward
                            : Icons.arrow_downward,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                    title: Text(
                      "Profit: +₹${trade.profitAmount.toStringAsFixed(0)}",
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Colors.green,
                      ),
                    ),
                    subtitle: Text(
                      "${trade.qty} Qty @ ${trade.entry} | Risk: -₹${trade.riskAmount.toStringAsFixed(0)}",
                    ),
                    trailing: Text(
                      trade.date.substring(0, 10),
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
