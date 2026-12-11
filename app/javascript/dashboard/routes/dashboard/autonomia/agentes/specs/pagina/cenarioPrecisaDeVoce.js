// #3672 — o mesmo material para a página ("N coisas no material precisam de você") e a gaveta ("Precisa de você · 1 de N"):
// as duas têm de chegar ao mesmo N. As horas são relativas a `agora`, porque a página anda no relógio de verdade.
const MINUTO = 60 * 1000;
const lido = { status: 'accepted', reviewed_at: '2026-12-10T12:00:00Z' };
const site = (id, extra = {}) => ({
  id,
  source_type: 'link',
  reference: `https://site${id}.com.br`,
  status: 'ready',
  review: lido,
  ...extra,
});
const pagina = n => ({
  titulo: `Página ${n}`,
  url: `https://loja.com.br/${n}`,
});

export const cenarioPrecisaDeVoce = (agora = Date.now()) => {
  const daqui = minutos => new Date(agora + minutos * MINUTO).toISOString();
  const fontes = [
    // Leitura ruim: o cartão do servidor (ocr-1), uma vez só.
    {
      id: 1,
      source_type: 'file',
      reference: 'tabela.pdf',
      status: 'ready',
      motivo: 'ocr',
      review: { status: 'needs_resend', reviewed_at: '2026-12-10T12:00:00Z' },
    },
    // O site que não deixa ler: a tela dá o passo (contar na conversa ou mandar arquivo). Conta.
    site(2, { status: 'failed', motivo: 'site_fechado', review: null }),
    // O site fora do ar com a nova leitura marcada: o sistema ainda está tentando. Não conta.
    site(3, {
      status: 'failed',
      motivo: 'site_fora_do_ar',
      nova_leitura_em: daqui(20),
      review: null,
    }),
    // Site lido com endereços sem o que ler (#3665): só a linha diz quantos. Não conta.
    site(4, {
      metadata: {
        site: {
          lidas: [pagina(1)],
          total: 1,
          nao_lidas: [
            {
              titulo: null,
              url: 'https://site4.com.br/x',
              motivo: 'redireciona',
            },
            {
              titulo: null,
              url: 'https://site4.com.br/y',
              motivo: 'nao_existe',
            },
          ],
        },
      },
    }),
    // A página que não abriu nem na nova tentativa: o cartão site_caiu. Conta.
    site(5, {
      metadata: {
        site: { lidas: [pagina(1)], caiu: [pagina(2)], desistiu: true },
      },
    }),
    // A página que não abriu, com a nova tentativa marcada: só o relógio da linha. Não conta.
    site(6, {
      metadata: {
        site: {
          lidas: [pagina(1)],
          caiu: [pagina(2)],
          nova_tentativa_em: daqui(15),
        },
      },
    }),
    // Duplicados: um cartão para os dois.
    {
      id: 7,
      source_type: 'file',
      reference: 'a.pdf',
      status: 'ready',
      review: lido,
    },
    {
      id: 8,
      source_type: 'file',
      reference: 'b.pdf',
      status: 'ready',
      review: lido,
    },
    // Erro nosso cuja nova leitura já passou da hora sem acontecer: agora é com a pessoa. Conta.
    {
      id: 9,
      source_type: 'file',
      reference: 'precos.docx',
      status: 'failed',
      motivo: 'erro_nosso',
      nova_leitura_em: daqui(-5),
      review: null,
    },
  ];
  const problemas = [
    { id: 'ocr-1', tipo: 'ocr', fontes: [1], nome: 'tabela.pdf' },
    {
      id: 'duplicado-7-8',
      tipo: 'duplicado',
      fontes: [7, 8],
      nome: 'a.pdf',
      outro: 'b.pdf',
      manter: 7,
      tirar: 8,
    },
  ];
  return {
    fontes,
    problemas,
    // A fila, na ordem da gaveta: o site que não abriu de novo, os cartões do servidor e os materiais só da linha.
    esperados: [
      'site-caiu-5',
      'ocr-1',
      'duplicado-7-8',
      'material-2',
      'material-9',
    ],
  };
};
