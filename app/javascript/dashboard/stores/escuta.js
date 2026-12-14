import { defineStore } from 'pinia';
import CallsAPI from 'dashboard/api/calls';
import {
  ouvir as abrirSom,
  mudarVolume,
  pararDeOuvir,
  prepararSom,
  retomarSom,
  somPausado,
} from 'dashboard/composables/somDaEscuta';

// Ouvir uma ligação ao vivo (#3890): a faixa "Em ligação agora" da página Ligações e o player de quem ouve, que fica
// aberto (ou diminuído numa barra fina) enquanto a pessoa navega pelo painel.

export const ESTADOS_DA_ESCUTA = Object.freeze({
  CONECTANDO: 'conectando',
  OUVINDO: 'ouvindo',
  RECONECTANDO: 'reconectando',
  NAO_DEU: 'nao_deu',
  TERMINOU: 'terminou',
  OUTRA_JANELA: 'outra_janela',
  SEM_PERMISSAO: 'sem_permissao',
  ACABOU: 'acabou',
  LOTADA: 'lotada',
  SEM_RECURSO: 'sem_recurso',
  NAO_ATENDIDA: 'nao_atendida',
});

const E = ESTADOS_DA_ESCUTA;
// Com o som de pé, ou voltando: a barra fina só existe nestes. Qualquer outro estado abre o player, para a pessoa ler.
const AO_VIVO = [E.CONECTANDO, E.OUVINDO, E.RECONECTANDO];
// O som que cai volta sozinho com senha nova, até 3 vezes; depois, "O som desta ligação não voltou".
export const TENTATIVAS = 3;
const ESPERA_ENTRE_TENTATIVAS_MS = 1500;
// "Você parou de ouvir para atender" some sozinho.
export const AVISO_DE_ATENDER_MS = 10000;
// Como o motor (ou a porta) fecha o som de quem ouve. O socket abre antes de o motor decidir, então as recusas também
// chegam aqui: a ligação ainda tocava (4413), já tem o máximo de ouvintes (4429), o motor não a conhece mais (4404) ou
// a caixa não tem o recurso (4403). 1000 = a ligação acabou; 4409 = a mesma pessoa abriu o som em outra janela.
const FECHOU = {
  1000: E.TERMINOU,
  // um motor que ainda não ouve (a imagem nova não subiu, ou voltou) recusa a senha: não adianta tentar de novo
  4401: E.SEM_RECURSO,
  4403: E.SEM_RECURSO,
  4404: E.ACABOU,
  4409: E.OUTRA_JANELA,
  4413: E.NAO_ATENDIDA,
  4429: E.LOTADA,
};
// As recusas do servidor, antes de abrir o som.
const RECUSOU = {
  sem_permissao: E.SEM_PERMISSAO,
  ligacao_acabou: E.ACABOU,
  lotada: E.LOTADA,
  sem_recurso: E.SEM_RECURSO,
  nao_atendida: E.NAO_ATENDIDA,
};

// A linha da faixa, como o servidor manda (Waha::Ligacoes::Escuta.dados).
export const daLinha = linha => ({
  id: linha.id,
  conversationDisplayId: linha.conversation_display_id,
  inboxId: linha.inbox_id,
  caixa: linha.inbox_name || '',
  inicio: linha.started_at ? linha.started_at * 1000 : null,
  emEsperaDesde: linha.em_espera_desde ? linha.em_espera_desde * 1000 : null,
  cliente: {
    nome: linha.cliente?.nome || '',
    avatar: linha.cliente?.avatar || '',
  },
  atende: {
    tipo: linha.atende?.tipo || '',
    nome: linha.atende?.nome || '',
    userId: linha.atende?.user_id || null,
  },
  ouvintes: (linha.ouvintes || []).map(o => ({
    userId: o.user_id,
    nome: o.nome,
  })),
  ouvir: linha.ouvir || 'sem_recurso',
});

// Para onde o player vai quando o socket fecha. Qualquer outro código (a rede caiu) tenta de novo.
export const estadoAoFechar = codigo => FECHOU[codigo] || E.RECONECTANDO;

const espera = ms =>
  new Promise(resolve => {
    setTimeout(resolve, ms);
  });

// Cada escuta (Ouvir, Ouvir de novo, Parar, um estado final) ganha uma vez nova. O que uma vez antiga ainda tinha em
// andamento (o pedido do som, a espera entre tentativas, os avisos do socket) confere a vez e desiste: sem isso, a
// resposta atrasada de um pedido antigo da mesma ligação reabria o som ou fechava o novo.
let vez = 0;
// O mesmo para a faixa: só a resposta do último pedido vale.
let pedidoDaFaixa = 0;

const estadoInicial = () => ({
  ligacao: null,
  estado: '',
  aberto: true,
  niveis: { cliente: 0, atendente: 0 },
  duracao: null,
  administradores: [],
  tentativa: 0,
  // o som chegou a tocar nesta escuta: a falha seguinte é "voltar", não "conectar"
  jaOuviu: false,
  // o navegador pausou o som (celular bloqueado, outra mídia): a tela pede um toque
  pausado: false,
});

// O foco só se move quando a própria pessoa agiu (Ouvir, Abrir, Diminuir, Ver a conversa). O que o sistema faz
// sozinho (a ligação terminou, o som pausou, outra ligação tocou) só é anunciado: mover o foco tiraria o que ela
// estiver digitando de onde estava.

export const useEscutaStore = defineStore('escuta', {
  state: () => ({
    // respondeu: o servidor já disse se a pessoa pode ouvir (carregou também vale depois de uma falha)
    agora: {
      carregou: false,
      respondeu: false,
      podeOuvir: false,
      maximo: 3,
      ligacoes: [],
    },
    volume: 1,
    // sobe a cada ação da pessoa que deve levar o foco ao player (ver acima)
    focar: 0,
    // "Você parou de ouvir para atender": { cliente, atende } da ligação que parou de ouvir, ou null.
    avisoDeAtender: null,
    ...estadoInicial(),
  }),

  getters: {
    // O player está na tela (aberto ou diminuído).
    ativo: state => Boolean(state.ligacao),
    // O som está de pé ou voltando: a linha da faixa diz "Você está ouvindo".
    ouvindoId: state =>
      AO_VIVO.includes(state.estado) ? state.ligacao?.id : null,
    // Só com o som de pé (ou voltando) o player pode virar a barra fina.
    aoVivo: state => AO_VIVO.includes(state.estado),
  },

  actions: {
    async carregarAgora() {
      pedidoDaFaixa += 1;
      const meu = pedidoDaFaixa;
      try {
        const { data } = await CallsAPI.agora();
        if (meu !== pedidoDaFaixa) return;
        this.agora = {
          carregou: true,
          respondeu: true,
          podeOuvir: data.pode_ouvir === true,
          maximo: data.maximo || 3,
          ligacoes: (data.ligacoes || []).map(daLinha),
        };
        this.acompanharAFaixa();
      } catch (_) {
        // A faixa é um extra da página: sem resposta, a lista de antes fica, e o próximo aviso tenta de novo.
        this.agora.carregou = true;
      }
    },

    // O player acompanha o que a faixa trouxe: quem atende muda numa passagem, e a chave tirada da função para o som.
    acompanharAFaixa() {
      if (!this.ligacao) return;
      // Só o som de pé (ou voltando) para: um player que já mostra o motivo (lotada, acabou) fica como está.
      if (!this.agora.podeOuvir) {
        if (this.aoVivo) this.mostrar(E.SEM_PERMISSAO);
        return;
      }
      const linha = this.agora.ligacoes.find(l => l.id === this.ligacao.id);
      if (linha) this.ligacao.atende = { ...linha.atende };
    },

    // A lista de quem ouve mudou (voice_call.ouvintes): a faixa acompanha sem pedir de novo.
    ouvintesMudaram(data) {
      const linha = this.agora.ligacoes.find(l => l.id === data.id);
      if (!linha) return;
      linha.ouvintes = (data.ouvintes || []).map(o => ({
        userId: o.user_id,
        nome: o.nome,
      }));
      // A lotação acompanha a lista: o Ouvir volta (ou some) sem esperar a próxima atualização da faixa.
      if (linha.ouvir !== 'sem_recurso')
        linha.ouvir =
          linha.ouvintes.length >= this.agora.maximo ? 'lotada' : 'pode';
    },

    async ouvir(linha) {
      if (this.ligacao) this.parar();
      vez += 1;
      // No toque, antes de qualquer espera: sem isso o celular deixa o som mudo.
      prepararSom();
      Object.assign(this, estadoInicial(), {
        ligacao: { ...linha },
        estado: E.CONECTANDO,
      });
      this.avisoDeAtender = null;
      this.focar += 1;
      await this.conectar();
    },

    async conectar() {
      const minha = vez;
      const id = this.ligacao?.id;
      try {
        const { data } = await CallsAPI.escuta(id);
        if (minha !== vez) return;
        await abrirSom(data.audio_url, {
          aoStatus: call => {
            if (minha === vez) this.aoStatus(call);
          },
          aoNivel: niveis => {
            if (minha !== vez) return;
            this.niveis = niveis;
            // só o som que chegou zera as tentativas: um motor que abre e fecha na hora não prende num laço
            this.tentativa = 0;
          },
          aoFechar: codigo => {
            if (minha === vez) this.aoFechar(codigo);
          },
          aoPausar: pausado => {
            if (minha !== vez) return;
            this.pausado = pausado;
            if (pausado) this.aberto = true;
          },
        });
        if (minha !== vez) return;
        mudarVolume(this.volume);
        this.estado = E.OUVINDO;
        this.jaOuviu = true;
        // o aviso de pausa só vem quando o estado muda: o som que já abre pausado (celular) é conferido aqui
        if (somPausado()) {
          this.pausado = true;
          this.aberto = true;
        }
      } catch (erro) {
        // um som mais novo tomou o lugar deste (ou a pessoa parou): quem o abriu cuida do resto
        if (erro?.substituido || minha !== vez) return;
        this.naoAbriu(erro);
      }
    },

    // O pedido foi recusado ou o som não abriu.
    naoAbriu(erro) {
      const resposta = erro?.response;
      const motivo = resposta?.data?.erro;
      const estado =
        RECUSOU[motivo] ||
        (resposta?.status === 404 ? E.ACABOU : null) ||
        (erro?.code && FECHOU[erro.code]);
      if (!estado || estado === E.RECONECTANDO) {
        this.tentarDeNovo();
        return;
      }
      if (estado === E.SEM_PERMISSAO)
        this.administradores = resposta.data.administradores || [];
      this.mostrar(estado);
    },

    // Um estado que não é "ao vivo": o som para, o player abre (a barra fina não diria nada) e a faixa se atualiza,
    // para a linha da ligação já mostrar o motivo (lotada, sem recurso, acabou) ou sumir (sem permissão).
    mostrar(estado) {
      vez += 1;
      pararDeOuvir();
      this.estado = estado;
      this.aberto = true;
      this.pausado = false;
      this.niveis = { cliente: 0, atendente: 0 };
      if (estado !== E.NAO_DEU && estado !== E.OUTRA_JANELA)
        this.carregarAgora();
    },

    aoStatus(call) {
      if (!this.ligacao) return;
      if (call.onHold === true)
        this.ligacao.emEsperaDesde = call.heldAt
          ? call.heldAt * 1000
          : this.ligacao.emEsperaDesde || Date.now();
      else if (call.onHold === false) this.ligacao.emEsperaDesde = null;
    },

    aoFechar(codigo) {
      if (!this.ligacao) return;
      const estado = estadoAoFechar(codigo);
      this.niveis = { cliente: 0, atendente: 0 };
      if (estado === E.RECONECTANDO) {
        this.tentarDeNovo();
        return;
      }
      if (estado === E.TERMINOU)
        this.duracao = this.ligacao.inicio
          ? Math.round((Date.now() - this.ligacao.inicio) / 1000)
          : null;
      this.mostrar(estado);
    },

    async tentarDeNovo() {
      const minha = vez;
      if (this.tentativa >= TENTATIVAS) {
        this.mostrar(E.NAO_DEU);
        return;
      }
      this.tentativa += 1;
      // Se o som nunca tocou, a tela continua em "Conectando": não há o que "trazer de volta".
      const estado = this.jaOuviu ? E.RECONECTANDO : E.CONECTANDO;
      this.estado = estado;
      await espera(ESPERA_ENTRE_TENTATIVAS_MS);
      if (minha !== vez || this.estado !== estado) return;
      await this.conectar();
    },

    // "Ouvir de novo" e "Ouvir aqui": começa outra vez, com as tentativas zeradas.
    async recomecar() {
      if (!this.ligacao) return;
      vez += 1;
      prepararSom();
      this.tentativa = 0;
      this.jaOuviu = false;
      this.estado = E.CONECTANDO;
      await this.conectar();
    },

    // "Ouvir de novo" do aviso "O som pausou".
    retomar() {
      retomarSom();
    },

    mudarVolume(valor) {
      this.volume = valor;
      mudarVolume(valor);
    },

    diminuir() {
      this.aberto = false;
      this.focar += 1;
    },

    abrir() {
      this.aberto = true;
      this.focar += 1;
    },

    parar() {
      vez += 1;
      pararDeOuvir();
      Object.assign(this, estadoInicial());
    },

    // Chegou uma ligação para quem está ouvindo: o player diminui e o cartão que toca fica na frente.
    chegouLigacao() {
      if (this.ouvindoId) this.aberto = false;
    },

    // Quem ouvia atendeu uma ligação: a escuta para, e um aviso diz por quê.
    atendeu() {
      if (!this.ouvindoId) {
        if (this.ligacao) this.parar();
        return;
      }
      const aviso = {
        cliente: this.ligacao.cliente.nome,
        atende: this.ligacao.atende.nome,
        em: Date.now(),
      };
      this.parar();
      this.avisoDeAtender = aviso;
      setTimeout(() => {
        if (this.avisoDeAtender?.em === aviso.em) this.avisoDeAtender = null;
      }, AVISO_DE_ATENDER_MS);
    },
  },
});
