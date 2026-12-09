// Estados do cartão da ligação da caixa WAHA (#3502).
export const ESTADOS = Object.freeze({
  TOCANDO: 'tocando',
  ABRINDO_MICROFONE: 'abrindo_microfone',
  MICROFONE_BLOQUEADO: 'microfone_bloqueado',
  SEM_MICROFONE: 'sem_microfone',
  MICROFONE_OCUPADO: 'microfone_ocupado',
  NAO_DEU: 'nao_deu',
  // O motor não respondeu a tempo: não dá para saber se a ligação conectou aqui.
  INCERTO: 'incerto',
  EM_LIGACAO: 'em_ligacao',
  RECONECTANDO: 'reconectando',
  ENCERRADA: 'encerrada',
  CAIU: 'caiu',
  SEM_SOM: 'sem_som',
  PERDIDA: 'perdida',
  JA_TERMINOU: 'ja_terminou',
  NO_CELULAR: 'no_celular',
  POR_COLEGA: 'por_colega',
  // Espera e passar para colega (#3512).
  EM_ESPERA: 'em_espera',
  PASSANDO: 'passando',
  FALANDO_COM_COLEGA: 'falando_com_colega',
  DESLIGOU_EM_ESPERA: 'desligou_em_espera',
  // Do lado do colega: a passagem não aconteceu (o cliente desligou, quem passou voltou, o tempo acabou).
  PASSAGEM_DESFEITA: 'passagem_desfeita',
});

// Ainda tocando no celular: o painel não atendeu (microfone ou motor), então o selo segue "Tocando".
export const AINDA_TOCANDO = [
  ESTADOS.TOCANDO,
  ESTADOS.MICROFONE_BLOQUEADO,
  ESTADOS.SEM_MICROFONE,
  ESTADOS.MICROFONE_OCUPADO,
  ESTADOS.NAO_DEU,
  ESTADOS.INCERTO,
];

// Problema com o microfone: a saída é tentar de novo ou atender no celular.
export const PROBLEMA_NO_MICROFONE = [
  ESTADOS.MICROFONE_BLOQUEADO,
  ESTADOS.SEM_MICROFONE,
  ESTADOS.MICROFONE_OCUPADO,
  ESTADOS.NAO_DEU,
  ESTADOS.INCERTO,
];

// O celular vem primeiro: o painel não atendeu (ou não sabe se atendeu) e o celular é o caminho certo agora.
export const CELULAR_PRIMEIRO = [
  ESTADOS.MICROFONE_BLOQUEADO,
  ESTADOS.NAO_DEU,
  ESTADOS.INCERTO,
];

// Acabou sem ninguém falar até o fim: a saída é escrever para o cliente.
export const ACABOU_SEM_CONVERSA = [
  ESTADOS.CAIU,
  ESTADOS.DESLIGOU_EM_ESPERA,
  ESTADOS.SEM_SOM,
  ESTADOS.PERDIDA,
  ESTADOS.JA_TERMINOU,
];

// Ligação perdida: o rascunho pede para o cliente ligar de novo, sem dizer que caiu.
export const RASCUNHO_DE_PERDIDA = [ESTADOS.PERDIDA, ESTADOS.JA_TERMINOU];

// O cliente ouve a música: quem atende pode sair do áudio sem a ligação cair.
export const CLIENTE_NA_MUSICA = [
  ESTADOS.EM_ESPERA,
  ESTADOS.PASSANDO,
  ESTADOS.FALANDO_COM_COLEGA,
];
