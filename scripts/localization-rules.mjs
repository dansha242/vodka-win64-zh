const CJK = /[\u3400-\u9fff]/

const ALLOWED_EXACT = new Set([
  'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K', 'L', 'M',
  'N', 'O', 'P', 'Q', 'R', 'S', 'T', 'U', 'V', 'W', 'X', 'Y', 'Z',
  'Alt', 'Caps', 'CapsLock', 'Ctrl', 'Enter', 'Esc', 'Backspace', 'Bksp',
  'Shift', 'Space', 'Tab', 'Menu', 'View', 'Mouse', 'LMB', 'RMB', 'MMB',
  'LS', 'RS', 'LS+RS', 'LB', 'RB', 'LT', 'RT', 'MB4', 'MB5',
  'D-Pad', 'Up', 'Down', 'Left', 'Right',
  'English', 'Deutsch', 'Español', 'Español (España)',
  'Español (Latinoamérica)', 'Français', 'Italiano', 'Polski',
  'Português (Brasil)', 'Português (Portugal)', 'Türkçe',
  '简体中文', '繁體中文', '한국어',
  'dlss\\', 'dlss-int8\\', 'fsr\\', 'mfg\\', 'streamline\\', 'xess\\', 'D3D12\\',
])

const ALLOWED_WORDS = new Set([
  'VODKA', 'LarpCity', 'AppData', 'GTA', 'VI', 'PC',
  'DLSS', 'FSR', 'XeSS', 'TAAU', 'DLAA', 'CAS', 'RCAS', 'FG', 'MFG', 'SR', 'RR',
  'Reflex', 'Streamline', 'FidelityFX', 'DirectStorage', 'Direct3D',
  'D3D12', 'DXGI', 'DXIL', 'SDK', 'SDL', 'Agility', 'Core', 'INT8', 'FP16',
  'Tensor', 'NVIDIA', 'GeForce', 'RTX', 'GTX', 'AMD', 'Radeon', 'Intel',
  'Arc', 'Microsoft', 'Windows', 'Steam', 'Input', 'Discord',
  'RivaTuner', 'SCUF', 'PlayStation', 'Xbox', 'DualSense', 'XeLL',
  'Vulkan', 'OpenGL', 'HDR', 'HDR10', 'SDR', 'VRR', 'G-SYNC', 'FreeSync',
  'BT.2020', 'PQ', 'GPU', 'CPU', 'RAM', 'VRAM', 'FPS', 'HUD', 'UI',
  'GB', 'GiB', 'MB', 'MiB', 'KB', 'ms', 'Hz', 'W', 'HTTP', 'HTTPS',
  'SHA', 'URL', 'INI', 'DLL', 'EXE', 'ZIP', 'JSON', 'CSS',
  'Series', 'S', 'X', 'Larp', 'City', 'Ultrawide',
  'Mip', 'mip', 'VSync', 'LOD', 'PS5', 'USB', 'Transformer', 'CNN', 'AI', 'Low',
  'outcome', 'Fluxer', 'skuza', 'mfg', 'dlss', 'fsr', 'xess', 'streamline',
  'Unlocker', 'Shader', 'Cache', 'Direct', 'Flip', 'Ko', 'fi', 'dashdogy',
])

const ALLOWED_PHRASES = [
  'LARP_GAME_LANGUAGE',
  'LARP_KEPT_MIPS_MB',
  'MFGUnlocker.dll',
  'MFG-Unlocker',
  'shader-replace',
  'Microsoft Basic Render Driver',
  'Direct Flip',
  '1% Low',
  'Ko-fi',
  'Direct3D 12 Agility SDK',
  'NVIDIA Streamline',
  'NVIDIA Reflex',
  'NVIDIA DLSS',
  'AMD FidelityFX',
  'Intel XeSS',
  'Steam Input',
  'VI-Ultrawide',
  'GTA VI',
  'GTA V',
  'Series S',
  'Series X',
  'SHA-256',
  'RivaTuner',
  'Direct3D',
  'DirectStorage',
  'FidelityFX',
  'MFGUnlocker.dll',
].sort((a, b) => b.length - a.length)

const TECHNICAL_PATTERNS = [
  /--[a-z0-9-]+/g,
  /\b[A-Za-z]:\\(?:[^\s\\/:*?"<>|·]+\\?)+/g,
  /\bhttps?:\/\/[^\s]+/g,
  /\b[A-Z][A-Z0-9]*(?:_[A-Z0-9]+)+\b/g,
  /\b[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+\b/g,
  /\b[A-Za-z0-9_.-]+\\[A-Za-z0-9_.-]+\b/g,
  /\b[\w.-]+\.(?:dll|exe|zip|ini|json|dxil|views|interface|txt|md|png|ico|nupkg|toml|lock)\b/gi,
  /\bv?\d+(?:\.\d+){1,3}(?:[-+][\w.-]+)?\b/gi,
  /\b\d+(?:\.\d+)?[×x]\d+(?:\.\d+)?\b/gi,
  /\b[A-Za-z0-9_.-]*\d[A-Za-z0-9_.-]*\b/g,
  /\b[A-Fa-f0-9]{32,64}\b/g,
  /\b\d+(?:\.\d+)?%/g,
]

function stripAllowed(text) {
  let result = text
  for (const phrase of ALLOWED_PHRASES) {
    result = result.replaceAll(phrase, ' ')
  }
  for (const pattern of TECHNICAL_PATTERNS) {
    result = result.replace(pattern, ' ')
  }
  return result
}

export function shouldIgnoreText(text) {
  const trimmed = String(text ?? '').trim()
  if (!trimmed || !/[A-Za-z]/.test(trimmed)) return true
  if (ALLOWED_EXACT.has(trimmed)) return true

  const residue = stripAllowed(trimmed)
  const words = residue.match(/[A-Za-z][A-Za-z0-9'’_-]*/g) ?? []
  return words.every(word => ALLOWED_EXACT.has(word) || ALLOWED_WORDS.has(word))
}

export function findUntranslated(text) {
  const trimmed = String(text ?? '').trim()
  if (!trimmed || shouldIgnoreText(trimmed)) return []
  // Any CJK text with a non-allowlisted English word is a mixed-language leak.
  return CJK.test(trimmed) || /[A-Za-z]/.test(trimmed) ? [trimmed] : []
}

export function summarizeFindings(findings) {
  const texts = [...new Set(
    findings
      .map(item => typeof item === 'string' ? item : item?.text)
      .filter(text => typeof text === 'string' && text.trim())
      .map(text => text.trim()),
  )]
  return { total: texts.length, texts }
}
