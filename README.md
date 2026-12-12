# BVN Godot 复刻课程项目

本仓库是一个课程作业项目，目标是使用 Godot 对《死神vs火影 / Bleach vs Naruto / BVN》进行复刻与还原。

## 运行与操作

使用 Godot 4.6.2 导入根目录的 `project.godot`。首次打开请等待资源导入完成，然后按 F5 运行。使用 GitHub 的 Download ZIP 时，请先完整解压。

当前支持本地双人对战。双方选定主角色和助战后，用左右方向键或 A/D 选择地图，确认后进入战斗。可选蓝染、鸣人和佐助，鸣人可先后变身为一尾、四尾，佐助可进入咒印形态。共 4 名助战、15 张地图。

| 操作 | P1 | P2 |
| --- | --- | --- |
| 移动和方向 | W A S D | 方向键 |
| 普攻、跳跃、瞬步 | J K L | 1 2 3 |
| 技能、必杀、助战 | U I O | 4 5 6 |
| 变身（300 气） | J + K | 1 + 2 |
| 从平台下落 | S + K | ↓ + 2 |

P 键可给双方补满主怒气。暂停菜单可查看当前形态的技能衔接与助战按键。游戏目前采用单回合对战，尚未覆盖原作全部角色与模式。

## 项目简介

原作团队在不久前开源了游戏内几乎所有素材和具体战斗逻辑，当然是以swf文件的形式，本项目则是用ffdec等工具来解码原swf文件，并用Godot进行游戏还原，介于水平有限，本项目有使用chatgpt5.5进行辅助。另外项目如有冒犯到原作团队，请联系我，我会处理。非商业盈利项目，仅供完成课题作业。

## 原始素材与源码出处

本项目使用和参考的原始 BVN 游戏源码、SWF / XFL / ActionScript 逻辑、素材资源来自 5DPLAY Game Studio 开源仓库。

主要参考来源：

- 5DPLAY-Game-Studio / BleachVsNaruto  
  https://github.com/5DPLAY-Game-Studio/BleachVsNaruto

- 5DPLAY-Game-Studio / BleachVsNaruto_FlashSrc  
  https://github.com/5DPLAY-Game-Studio/BleachVsNaruto_FlashSrc

- 5DPLAY-Game-Studio / BleachVsNaruto_TagAssets  
  https://github.com/5DPLAY-Game-Studio/BleachVsNaruto_TagAssets

- 5DPLAY-Game-Studio / assets_lib  
  https://github.com/5DPLAY-Game-Studio/assets_lib

详细出处说明见 ATTRIBUTION.md。

## 说明

本项目仅用于课程作业、学习和复刻练习，不用于商业用途。

《死神》《火影忍者》及相关角色版权归各自权利方所有。  
BVN 原始项目与素材版权归原作者和 5DPLAY Game Studio 所有。  
本项目保留对原始项目和素材来源的明确标注。
