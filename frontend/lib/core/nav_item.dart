import 'package:flutter/material.dart';

class NavItem {
  final String label;
  final IconData icon;
  final Widget Function(BuildContext) builder;
  const NavItem(this.label, this.icon, this.builder);
}

class NavGroup {
  final String title;
  final List<NavItem> items;
  const NavGroup(this.title, this.items);
}
