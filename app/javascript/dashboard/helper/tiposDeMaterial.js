// #1431 (PR 2b, #3536) — os formatos de arquivo que a base do agente lê, numa lista só: bate com
// Autonomia::Agents::Source::SOURCE_TYPES (sem `link` e sem `foto`, que têm caminho próprio). Toda tela que
// recebe material usa esta lista; acrescentar um formato é mudar só aqui e no modelo.
export const TIPOS_DE_MATERIAL = [
  'pdf',
  'docx',
  'xlsx',
  'csv',
  'pptx',
  'txt',
  'md',
  'json',
];

export const ACEITA_MATERIAL = TIPOS_DE_MATERIAL.map(tipo => `.${tipo}`).join(
  ','
);

// A extensão é o que vem depois do último ponto; o nome sem ponto não tem extensão.
export const extensaoDe = (nome = '') => {
  const ponto = (nome || '').lastIndexOf('.');
  return ponto < 0 ? '' : nome.slice(ponto + 1).toLowerCase();
};

export const ehMaterial = nome => TIPOS_DE_MATERIAL.includes(extensaoDe(nome));
