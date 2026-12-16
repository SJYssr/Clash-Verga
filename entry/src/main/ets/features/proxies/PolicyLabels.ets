import { nameMonogram } from '../../components/NameMonogram';
import { displayNodeText, nodeRegionCode } from '../../components/NodeRegion';

const POLICY_FLAGS: RegExp = new RegExp('\\p{Regional_Indicator}{2}\\uFE0F?', 'gu');

// 国旗已经由地区方块表达，只清理显示文本，不能改变用于查找和保存选择的原名。
export function policyName(name: string): string {
  const text = name.replace(POLICY_FLAGS, '').trim();
  return text || displayNodeText(name);
}

export function policyCode(name: string): string {
  const flag = nodeRegionCode(name);
  if (flag !== '') { return flag; }
  if (/香港|hong\s*kong|(?:^|[^a-z])hk(?![a-z])/i.test(name)) { return 'HK'; }
  if (/日本|东京|東京|大阪|japan|tokyo|osaka|(?:^|[^a-z])jp(?![a-z])/i.test(name)) { return 'JP'; }
  if (/新加坡|狮城|獅城|singapore|(?:^|[^a-z])sg(?![a-z])/i.test(name)) { return 'SG'; }
  if (/美国|美國|洛杉矶|圣何塞|西雅图|纽约|united\s*states|(?:^|[^a-z])usa?(?![a-z])/i.test(name)) { return 'US'; }
  if (/德国|德國|法兰克福|法蘭克福|germany|frankfurt|(?:^|[^a-z])de(?![a-z])/i.test(name)) { return 'DE'; }
  return nameMonogram(name);
}
