import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/api_service.dart';
import '../../services/api_client.dart';
import '../../models/college_model.dart';
import '../../state/auth_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';

/// Add Branch form, reached from a college's detail screen. Mirrors the web
/// app's CollegeDetail "Add Branch" modal and POST /api/colleges/:id/branches
/// (label, address, city, state, pincode required by the backend).
class AddBranchScreen extends StatefulWidget {
  final College college;
  const AddBranchScreen({super.key, required this.college});

  @override
  State<AddBranchScreen> createState() => _AddBranchScreenState();
}

class _AddBranchScreenState extends State<AddBranchScreen> {
  final _formKey = GlobalKey<FormState>();

  final _labelCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _stateCtrl = TextEditingController();
  final _pincodeCtrl = TextEditingController();

  bool _submitting = false;

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    final auth = context.read<AuthState>();
    final userId = (auth.user?['_id'] ?? auth.user?['id'])?.toString();
    if (userId == null || userId.isEmpty) {
      _showError('You must be logged in to perform this action.');
      return;
    }

    setState(() => _submitting = true);
    try {
      final updatedCollege = await ApiService.addBranch(
        collegeId: widget.college.id,
        label: _labelCtrl.text.trim(),
        address: _addressCtrl.text.trim(),
        city: _cityCtrl.text.trim(),
        state: _stateCtrl.text.trim(),
        pincode: _pincodeCtrl.text.trim(),
        userId: userId,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Branch added successfully!'), backgroundColor: Colors.green),
        );
        Navigator.pop(context, updatedCollege);
      }
    } catch (e) {
      print('Error adding branch: $e');
      String errorMsg = e.toString();
      if (e is ApiException && e.data != null) {
        errorMsg = e.data!['message'] ?? e.message;
      }
      _showError(errorMsg);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _showError(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: Colors.red),
    );
  }

  @override
  void dispose() {
    _labelCtrl.dispose();
    _addressCtrl.dispose();
    _cityCtrl.dispose();
    _stateCtrl.dispose();
    _pincodeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Add Branch — ${widget.college.name}')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: ListView(
            children: [
              _buildTextField(_labelCtrl, 'Branch Name', Icons.apartment_outlined, true),
              const SizedBox(height: 14),
              _buildTextField(
                _addressCtrl,
                'Address (optional — defaults to branch name)',
                Icons.location_on_outlined,
                false,
              ),
              const SizedBox(height: 14),
              _buildTextField(_cityCtrl, 'City', Icons.location_city_outlined, true),
              const SizedBox(height: 14),
              _buildTextField(_stateCtrl, 'State', Icons.map_outlined, true),
              const SizedBox(height: 14),
              _buildTextField(
                _pincodeCtrl,
                'Pincode',
                Icons.pin_drop_outlined,
                true,
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 24),
              AppButton(
                label: _submitting ? 'Adding...' : 'Add Branch',
                fullWidth: true,
                icon: Icons.add_rounded,
                onPressed: _submitting ? null : _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTextField(
    TextEditingController controller,
    String label,
    IconData icon,
    bool required, {
    TextInputType? keyboardType,
  }) {
    return TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      style: AppTheme.body(size: 14, color: AppColors.ink900),
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, color: AppColors.ink500),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(kRadiusMd),
        ),
      ),
      validator: (value) {
        if (required && (value == null || value.trim().isEmpty)) {
          return 'Please enter $label';
        }
        return null;
      },
    );
  }
}
