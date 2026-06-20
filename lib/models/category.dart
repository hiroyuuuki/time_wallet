import 'package:flutter/material.dart';

class Category {
  final String id;
  final String name;
  final String? parentId;
  final Color color;
  final IconData icon;

  const Category({
    required this.id,
    required this.name,
    this.parentId,
    required this.color,
    required this.icon,
  });

  bool get isParent => parentId == null;
}

const List<Category> kDefaultCategories = [
  Category(id: 'work', name: '仕事', color: Color(0xFF2563EB), icon: Icons.work_outline),
  Category(id: 'work_meeting', name: '会議', parentId: 'work', color: Color(0xFF3B82F6), icon: Icons.groups_outlined),
  Category(id: 'work_dev', name: '開発', parentId: 'work', color: Color(0xFF60A5FA), icon: Icons.code),
  Category(id: 'work_other', name: '業務その他', parentId: 'work', color: Color(0xFF93C5FD), icon: Icons.business_center_outlined),
  Category(id: 'life', name: '生活', color: Color(0xFF16A34A), icon: Icons.home_outlined),
  Category(id: 'life_meals', name: '食事', parentId: 'life', color: Color(0xFF22C55E), icon: Icons.restaurant_outlined),
  Category(id: 'life_commute', name: '移動', parentId: 'life', color: Color(0xFF4ADE80), icon: Icons.directions_transit_outlined),
  Category(id: 'life_sleep', name: '睡眠', parentId: 'life', color: Color(0xFF16A34A), icon: Icons.bedtime_outlined),
  Category(id: 'life_chores', name: '家事', parentId: 'life', color: Color(0xFF86EFAC), icon: Icons.cleaning_services_outlined),
  Category(id: 'exercise', name: '運動', color: Color(0xFFEA580C), icon: Icons.fitness_center),
  Category(id: 'hobby', name: '趣味', color: Color(0xFF9333EA), icon: Icons.palette_outlined),
  Category(id: 'break_rest', name: '休憩', color: Color(0xFF6B7280), icon: Icons.coffee_outlined),
  Category(id: 'other', name: 'その他', color: Color(0xFF9CA3AF), icon: Icons.more_horiz),
];

Category? findCategory(String id) {
  try {
    return kDefaultCategories.firstWhere((c) => c.id == id);
  } catch (_) {
    return null;
  }
}
