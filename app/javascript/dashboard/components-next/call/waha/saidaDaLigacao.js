// A ligação feita pelo atendente no cartão (#3509). O CartaoDaLigacao é o mesmo de quem recebe; aqui fica só o que
// muda quando é o atendente que liga: o selo, a caixa de aviso e o texto de "chamando". As ações ficam em
// AcoesDaSaida.vue. Poucos estados para quem atende: o que não muda a ação vira o título ou o texto do mesmo cartão
// (ocupado, recusou, não atendeu e não chegou são um só, com Mandar mensagem e Tentar de novo).
import {
  ESTADOS,
  CHAMANDO_O_CLIENTE,
  SEM_RESPOSTA,
  NAO_SAIU,
  PROBLEMA_NO_MICROFONE,
} from './estados';

// Estados da ligação feita em que o cartão mostra as ações de AcoesDaSaida (e não as de quem recebe).
export const ACOES_DE_SAIDA = [
  ESTADOS.ABRINDO_MICROFONE,
  ...CHAMANDO_O_CLIENTE,
  ...SEM_RESPOSTA,
  ...NAO_SAIU,
  ...PROBLEMA_NO_MICROFONE,
  ESTADOS.CAIU,
  ESTADOS.SEM_SOM,
];

const SELO_PROPRIO = {
  [ESTADOS.ABRINDO_MICROFONE]: { chave: 'PREPARANDO', cor: 'text-n-teal-11' },
  [ESTADOS.CHAMANDO]: { chave: 'CHAMANDO', cor: 'text-n-teal-11', pulsa: true },
  [ESTADOS.TOCANDO_NO_CLIENTE]: {
    chave: 'CHAMANDO',
    cor: 'text-n-teal-11',
    pulsa: true,
  },
};

// O selo do canto, ou null para usar o de quem recebe (em ligação, reconectando, encerrada).
export const seloDaSaida = (estado, tx) => {
  const proprio = SELO_PROPRIO[estado];
  if (proprio) return { ...proprio, texto: tx(proprio.chave) };
  if (NAO_SAIU.includes(estado) || PROBLEMA_NO_MICROFONE.includes(estado))
    return { texto: tx('NAO_LIGOU_SELO'), cor: 'text-n-slate-11' };
  if (SEM_RESPOSTA.includes(estado))
    return {
      texto: tx(
        estado === ESTADOS.RECUSADA ? 'RECUSOU_SELO' : 'SEM_RESPOSTA_SELO'
      ),
      cor: 'text-n-amber-11',
    };
  return null;
};

// "Chamando o celular de Carlos…", embaixo do contato enquanto chama.
export const textoDeChamando = (estado, nome, tx) => {
  if (!CHAMANDO_O_CLIENTE.includes(estado)) return '';
  return estado === ESTADOS.CHAMANDO
    ? tx('SAIDA.CHAMANDO_TEXTO', { nome })
    : tx('SAIDA.TOCANDO_TEXTO', { nome });
};

const TITULO_DE_NAO_ATENDER = {
  [ESTADOS.OCUPADO]: 'SAIDA.TITULO_OCUPADO',
  [ESTADOS.RECUSADA]: 'SAIDA.TITULO_RECUSADA',
  [ESTADOS.NAO_ATENDEU]: 'SAIDA.NAO_ATENDEU_TITULO',
  [ESTADOS.NAO_CHEGOU]: 'SAIDA.TITULO_NAO_CHEGOU',
};
const MOTIVO_DE_NAO_ATENDER = {
  [ESTADOS.OCUPADO]: 'SAIDA.MOTIVO_OCUPADO',
  [ESTADOS.RECUSADA]: 'SAIDA.MOTIVO_RECUSADA',
  [ESTADOS.NAO_ATENDEU]: 'SAIDA.MOTIVO_NAO_ATENDEU',
  [ESTADOS.NAO_CHEGOU]: 'SAIDA.MOTIVO_NAO_CHEGOU',
};
const COMO_RESOLVER = {
  [ESTADOS.SEM_MICROFONE]: 'SAIDA.SEM_MICROFONE_TEXTO',
  [ESTADOS.MICROFONE_OCUPADO]: 'SAIDA.OCUPADO_TEXTO',
  [ESTADOS.NAO_LIGOU]: 'SAIDA.NAO_LIGOU_TEXTO',
};

// A outra ligação desta pessoa, em outra aba ou aparelho: em curso dá para abrir aqui; chamando, espera acabar.
export const outraEmCurso = outra => outra?.status === 'in-progress';
const textoDeJaEmLigacao = (outra, tx) => {
  if (!outra) return tx('SAIDA.JA_EM_LIGACAO_SEM_NOME');
  const atual = outra.caller?.name || outra.caller?.phone || '';
  return outraEmCurso(outra)
    ? tx('SAIDA.JA_EM_LIGACAO_TEXTO', { atual })
    : tx('SAIDA.JA_CHAMANDO_TEXTO', { atual });
};

// A quem pedir para reconectar: "Ana", "Ana ou Bia", "Ana, Bia ou Caio"; sem nomes, o administrador.
const quemPedir = (nomes, tx) => {
  if (!nomes?.length) return tx('SAIDA.O_ADMINISTRADOR');
  if (nomes.length === 1) return nomes[0];
  return `${nomes.slice(0, -1).join(', ')} ${tx('SAIDA.OU')} ${nomes.at(-1)}`;
};

// Caixa oficial com o Híbrido (#3748) e a janela de 24 horas fechada: a ligação e o texto livre esperam, mas o modelo
// do WhatsApp sai pela oficial.
export const soModelo = saida =>
  Boolean(saida?.hibrido && !saida.mensagemSai && saida.temModelo);

// Caixa oficial com o Híbrido: o cliente escreveu por esta conversa, então a mensagem (ou o modelo) chega a ele mesmo
// sem o número achado para ligar.
export const mensagemChega = saida =>
  Boolean(saida?.hibrido && (saida.mensagemSai || soModelo(saida)));

const avisoDeEstado = (estado, saida, nome, tx) => {
  switch (estado) {
    case ESTADOS.ABRINDO_MICROFONE:
      // Microfone liberado: o servidor ainda prepara a ligação (#3564), e o celular do cliente não toca ainda.
      if (saida?.microfonePronto)
        return {
          tom: 'azul',
          icone: 'i-ph-phone-outgoing-bold',
          titulo: tx('SAIDA.PREPARANDO_TITULO', { nome }),
          texto: tx('SAIDA.PREPARANDO_TEXTO', { nome }),
        };
      return {
        tom: 'azul',
        icone: 'i-ph-microphone-bold',
        titulo: tx('SAIDA.PERMITIR_TITULO'),
        texto: tx('SAIDA.PERMITIR_TEXTO'),
      };
    case ESTADOS.MICROFONE_BLOQUEADO:
      return {
        tom: 'ambar',
        icone: 'i-ph-microphone-slash-bold',
        titulo: tx('SAIDA.NAO_LIGOU_TITULO'),
        texto: tx('SAIDA.BLOQUEADO_TEXTO'),
        passos: [
          tx('BLOQUEADO_PASSO_1'),
          tx('BLOQUEADO_PASSO_2'),
          tx('SAIDA.BLOQUEADO_PASSO_3'),
        ],
      };
    case ESTADOS.SEM_WHATSAPP:
      // Caixa oficial com o Híbrido (#3748): o cliente escreve por esta conversa, então ele tem WhatsApp; só a ligação
      // não achou o número. O texto diz como falar com ele agora: mensagem, modelo ou, sem os dois, nada por enquanto.
      if (saida?.hibrido) {
        let texto = 'SAIDA.HIBRIDO_SEM_WHATSAPP_SEM_JANELA';
        if (saida.mensagemSai) texto = 'SAIDA.HIBRIDO_SEM_WHATSAPP_TEXTO';
        else if (soModelo(saida)) texto = 'SAIDA.HIBRIDO_SEM_WHATSAPP_MODELO';
        return {
          tom: 'ambar',
          icone: 'i-ph-address-book-bold',
          titulo: tx('SAIDA.HIBRIDO_SEM_WHATSAPP_TITULO', { nome }),
          texto: tx(texto, { nome }),
        };
      }
      return {
        tom: 'ambar',
        icone: 'i-ph-address-book-bold',
        titulo: tx('SAIDA.SEM_WHATSAPP_TITULO', { nome }),
        texto: tx('SAIDA.SEM_WHATSAPP_TEXTO', { nome }),
      };
    case ESTADOS.CAIXA_DESCONECTADA:
      // Caixa oficial com o Híbrido (#3748): a ligação espera o QR Code; a mensagem sai pela oficial se a janela de 24
      // horas está aberta; fechada, o modelo sai (se a caixa tem um).
      if (saida.hibrido) {
        let sufixo = '_SEM_JANELA';
        if (saida.mensagemSai) sufixo = '';
        else if (soModelo(saida)) sufixo = '_MODELO';
        return {
          tom: 'ambar',
          icone: 'i-ph-plugs-bold',
          titulo: tx('SAIDA.HIBRIDO_DESCONECTADO_TITULO'),
          texto: saida.podeReconectar
            ? tx(`SAIDA.HIBRIDO_DESCONECTADO_ADMIN${sufixo}`)
            : tx(`SAIDA.HIBRIDO_DESCONECTADO_ATENDENTE${sufixo}`, {
                nomes: quemPedir(saida.quemReconecta, tx),
              }),
        };
      }
      return {
        tom: 'ambar',
        icone: 'i-ph-plugs-bold',
        titulo: tx('SAIDA.DESCONECTADA_TITULO'),
        texto: saida.podeReconectar
          ? tx('SAIDA.DESCONECTADA_ADMIN')
          : tx('SAIDA.DESCONECTADA_ATENDENTE', {
              nomes: quemPedir(saida.quemReconecta, tx),
            }),
      };
    case ESTADOS.LIMITE:
      return {
        tom: 'neutro',
        icone: 'i-ph-clock-bold',
        titulo: tx('SAIDA.LIMITE_TITULO'),
        texto: tx('SAIDA.LIMITE_TEXTO'),
      };
    case ESTADOS.JA_EM_LIGACAO:
      return {
        tom: 'ambar',
        icone: 'i-ph-phone-call-bold',
        titulo: tx('SAIDA.JA_EM_LIGACAO_TITULO'),
        texto: textoDeJaEmLigacao(saida.outra, tx),
      };
    case ESTADOS.CAIU:
    case ESTADOS.SEM_SOM:
      return {
        tom: 'neutro',
        icone: 'i-ph-phone-disconnect-bold',
        titulo: tx('CAIU_TITULO'),
        texto: tx('SAIDA.CAIU_TEXTO'),
      };
    default:
      return undefined;
  }
};

// A caixa de aviso da ligação feita: { tom, icone, titulo, texto, passos?, rodape? }, null para nenhuma, ou undefined
// para usar a de quem recebe. `saida` = { podeReconectar, quemReconecta (nomes), hibrido,
// mensagemSai, temModelo, outra }.
export const avisoDaSaida = (estado, saida, nome, tx) => {
  if (CHAMANDO_O_CLIENTE.includes(estado)) return null;
  if (SEM_RESPOSTA.includes(estado))
    return {
      tom: 'neutro',
      icone: 'i-ph-phone-slash-bold',
      titulo: tx(TITULO_DE_NAO_ATENDER[estado], { nome }),
      texto: tx(MOTIVO_DE_NAO_ATENDER[estado]),
      rodape: tx('SAIDA.FICA_REGISTRADA'),
    };
  if (COMO_RESOLVER[estado])
    return {
      tom: 'ambar',
      icone:
        estado === ESTADOS.NAO_LIGOU
          ? 'i-ph-warning-circle-bold'
          : 'i-ph-microphone-slash-bold',
      titulo: tx('SAIDA.NAO_LIGOU_TITULO'),
      texto: tx(COMO_RESOLVER[estado]),
    };
  return avisoDeEstado(estado, saida, nome, tx);
};

// Onde o cartão leva para reconectar a caixa desconectada, pelo caminho que o servidor deu
// (Waha::Conexoes::QuemReconecta): a aba de conexão da caixa WAHA, a página WhatsApp API da caixa oficial com o
// Híbrido (#3748, o QR Code fica lá) ou a tela do convite.
const ABA_DO_CAMINHO = { gestor: 'connection', hibrido: 'whatsapp-api' };
export const rotaParaReconectar = (caminho, params) => {
  const aba = ABA_DO_CAMINHO[caminho];
  return aba
    ? { name: 'settings_inbox_show', params: { ...params, tab: aba } }
    : { name: 'autonomia_invite_connection', params };
};
