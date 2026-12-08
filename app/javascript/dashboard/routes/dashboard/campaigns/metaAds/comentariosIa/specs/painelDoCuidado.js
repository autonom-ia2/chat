// O Painel do servidor como chega à tela (contrato: docs/audit/2026-10-30-2212-contrato-api.md), com a Ana respondendo na
// caixa. Cada teste muda só o que importa para ele. Sem `follow_available` (a Página), não há o passo de seguir.
export const ANA = {
  id: 3,
  name: 'Ana',
  atende_direct: true,
  so_comentarios: false,
};
export const BIA = {
  id: 7,
  name: 'Bia',
  atende_direct: false,
  so_comentarios: true,
};
export const rede = (extra = {}) => ({
  network: 'instagram',
  caixa: 'Loja no Instagram',
  motivo: null,
  escolhido: false,
  agente: ANA,
  direct: { id: ANA.id, name: ANA.name },
  ...extra,
});
export const painelDoCuidado = (extra = {}) => ({
  status: 'ready',
  network: 'instagram',
  private_available: true,
  care: 'off',
  care_id: null,
  message: '',
  para_quem: '',
  phrases: ['Te mandei no privado!'],
  read_old: false,
  results: { sent: 0, replied: 0, public: 0, skipped: 0 },
  unanswered: 0,
  older: 0,
  to_see: [],
  hidden: [],
  modes: [],
  responders: [rede()],
  agents: [ANA, BIA],
  writes: true,
  temas: [],
  assunto_proibido: '',
  tom: '',
  follow_available: false,
  delivery: null,
  invite_text: '',
  path_texts: {},
  button: null,
  file: null,
  ...extra,
});

// Como o privado chega quando o dono não mexeu em nada e não há o passo de seguir (#3306): vai na prévia e em "Ligar".
export const ENTREGA_DIRETA = { delivery: 'direct', button: null, file: null };
