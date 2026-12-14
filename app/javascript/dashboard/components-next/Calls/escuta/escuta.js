// Ouvir uma ligação ao vivo (#3890): o que a faixa e o player decidem, fora dos componentes para o teste.

// O que a linha da faixa mostra no lugar do Ouvir.
export const ACAO_DA_LINHA = Object.freeze({
  OUVIR: 'ouvir',
  OUVINDO: 'ouvindo',
  SEM_RECURSO: 'sem_recurso',
  LOTADA: 'lotada',
  VOCE_EM_LIGACAO: 'voce_em_ligacao',
});

// `ouvindoId`: a ligação que esta pessoa já ouve; `emLigacao`: ela mesma está numa ligação (ouvir pararia a dela);
// `eu`: quem olha. Lotada com ela mesma entre os ouvintes (em outra janela) não é lotada para ela: o som vem para cá.
export const acaoDaLinha = (
  linha,
  { ouvindoId = null, emLigacao = false, eu = null }
) => {
  if (linha.id === ouvindoId) return ACAO_DA_LINHA.OUVINDO;
  if (linha.ouvir === 'sem_recurso') return ACAO_DA_LINHA.SEM_RECURSO;
  const jaOuco = (linha.ouvintes || []).some(o => o.userId === eu);
  if (linha.ouvir === 'lotada' && !jaOuco) return ACAO_DA_LINHA.LOTADA;
  if (emLigacao) return ACAO_DA_LINHA.VOCE_EM_LIGACAO;
  return ACAO_DA_LINHA.OUVIR;
};

// "Marina", "Marina e Pedro", "Marina, Pedro e Carla", no idioma do painel.
export const listaDeNomes = (nomes, locale = 'pt-BR') =>
  new Intl.ListFormat(String(locale).replace('_', '-'), {
    type: 'conjunction',
  }).format(nomes.filter(Boolean));

// Os ouvintes que a pessoa vê numa linha ou no cartão: ela mesma fica de fora (já sabe que está ouvindo).
export const outrosOuvintes = (ouvintes, eu) =>
  (ouvintes || []).filter(o => o.userId !== eu).map(o => o.nome);

// mm:ss, ou h:mm:ss passando de uma hora.
export const tempoDecorrido = segundos => {
  const total = Math.max(0, Math.floor(segundos || 0));
  const h = Math.floor(total / 3600);
  const m = Math.floor((total % 3600) / 60);
  const s = String(total % 60).padStart(2, '0');
  return h ? `${h}:${String(m).padStart(2, '0')}:${s}` : `${m}:${s}`;
};

// O medidor de cada lado: alturas em classes do Tailwind (sem estilo solto), da mais baixa à mais alta.
export const ALTURAS = Object.freeze([
  'h-1',
  'h-1.5',
  'h-2',
  'h-3',
  'h-4',
  'h-5',
  'h-6',
]);
export const BARRAS = 20;
// Abaixo disto, o lado está calado.
export const SILENCIO = 0.04;

export const alturaDaBarra = nivel =>
  ALTURAS[
    Math.min(
      ALTURAS.length - 1,
      Math.round(Math.max(0, nivel) * (ALTURAS.length - 1))
    )
  ];

// Acrescenta um nível ao histórico do medidor, mantendo as últimas BARRAS.
export const comNivel = (historico, nivel) =>
  [...historico, nivel].slice(-BARRAS);

export const historicoVazio = () => Array(BARRAS).fill(0);
