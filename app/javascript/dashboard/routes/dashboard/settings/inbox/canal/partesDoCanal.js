// #3669 — as partes da tela do canal conectado (menu à esquerda, pílulas no celular). Cada parte junta abas da tela de
// sempre; a parte só aparece quando o canal tem ao menos uma das abas dela. A Visão geral aparece sempre.
// Enquanto uma parte não é refeita (PRs 2 a 8 da #3669), ela mostra as abas de hoje, nesta ordem, dentro da moldura.
// A parte refeita (`refeita: true`) tem componente próprio e não mostra mais as abas; elas continuam aqui para o menu,
// para os endereços antigos e para a tela de sempre, sem a flag.
export const VISAO_GERAL = 'visao-geral';

export const PARTES = [
  {
    chave: VISAO_GERAL,
    icone: 'i-lucide-activity',
    // A conexão do WhatsApp do celular e a saúde da conta (oficial e Twilio) moram na Visão geral.
    abas: ['connection', 'whatsapp-health', 'twilio-health'],
  },
  {
    chave: 'quem-atende',
    icone: 'i-lucide-users',
    abas: ['collaborators', 'bot-configuration'],
    refeita: true,
  },
  {
    // #4012: só no Instagram, com a flag; não vem de nenhuma aba de sempre.
    chave: 'trazer-conversas',
    icone: 'i-lucide-message-circle-plus',
    abas: ['trazer-conversas'],
    refeita: true,
    frase: 'FRASE',
  },
  {
    chave: 'horario',
    icone: 'i-lucide-clock',
    abas: ['business-hours', 'csat'],
    refeita: true,
  },
  {
    chave: 'ligacoes',
    icone: 'i-lucide-phone',
    abas: ['ligacoes', 'voice-configuration', 'calls-configuration'],
  },
  {
    chave: 'depois-de-24-horas',
    icone: 'i-lucide-refresh-cw',
    abas: ['whatsapp-api'],
    refeita: true,
    // #3748: na coexistência não há a parte Ligações; o link antigo das ligações abre aqui, no bloco Atender ligações.
    tambem: ['ligacoes', 'calls-configuration'],
  },
  {
    chave: 'no-seu-site',
    icone: 'i-lucide-globe',
    abas: ['pre-chat-form'],
    refeita: true,
  },
  {
    chave: 'mais-ajustes',
    icone: 'i-lucide-sliders-horizontal',
    abas: ['inbox-settings', 'configuration'],
    refeita: true,
  },
];

// As partes deste canal, a partir das abas que a tela de sempre mostraria para ele. `ligacoesNo24h` (#3748): o bloco
// Atender ligações mora em Depois de 24 horas, e o menu diz isso (`descricao`, a chave do texto da parte).
export const partesDoCanal = (
  chavesDasAbas,
  { ligacoesNo24h = false } = {}
) => {
  const tem = new Set(chavesDasAbas);
  return PARTES.map(parte => ({
    ...parte,
    abas: parte.abas.filter(aba => tem.has(aba)),
    descricao:
      ligacoesNo24h && parte.chave === 'depois-de-24-horas'
        ? 'DESCRICAO_COM_LIGACOES'
        : 'DESCRICAO',
  })).filter(parte => parte.chave === VISAO_GERAL || parte.abas.length);
};

// O endereço pode trazer o nome de uma parte ou de uma aba antiga (links de antes, o botão "Conectar de novo" da lista
// leva a "connection"): os dois abrem a parte certa. Nome desconhecido abre a Visão geral.
export const parteDoEndereco = (partes, nome) => {
  if (!nome) return VISAO_GERAL;
  const parte =
    partes.find(({ chave, abas }) => chave === nome || abas.includes(nome)) ||
    partes.find(({ tambem }) => tambem?.includes(nome));
  return parte ? parte.chave : VISAO_GERAL;
};
