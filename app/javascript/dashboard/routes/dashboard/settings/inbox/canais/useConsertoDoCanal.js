// #3614 — o que aconteceu com um canal e o passo para resolver, numa frase e num botão. Usado pelo cartão e pelo
// "Comece por aqui" do topo da tela, para os dois dizerem a mesma coisa.
// A aba Conexão já mostra o QR (caiu, nunca conectou) e o que fazer com o número bloqueado; o pedido de login mostra o
// "Entrar de novo" no topo da tela do canal.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { haQuantoTempo } from './haQuantoTempo';
import { ESTADOS, plataformaDoLogin } from './estadoDoCanal';

const ACOES = {
  [ESTADOS.CAIU]: { chave: 'CONECTAR_DE_NOVO', aba: 'connection' },
  [ESTADOS.NUNCA_CONECTOU]: { chave: 'CONECTAR', aba: 'connection' },
  [ESTADOS.BLOQUEADO]: { chave: 'VER_O_QUE_FAZER', aba: 'connection' },
  [ESTADOS.OUTRO_NUMERO]: { chave: 'CONECTAR_CERTO', aba: 'connection' },
  [ESTADOS.PEDE_LOGIN]: { chave: 'ENTRAR' },
  // #3793 PR 7: o caminho de cada motivo está no cartão do topo da tela do canal, em qualquer parte. Mais ajustes já
  // abre a senha e o endereço do servidor; com a tela de abas de sempre (sem canal_conectado_novo), é a aba deles.
  [ESTADOS.EMAIL_PARADO]: { chave: 'VER_O_QUE_FAZER', aba: 'configuration' },
  [ESTADOS.EMAIL_NAO_SAI]: { chave: 'VER_O_QUE_FAZER', aba: 'configuration' },
  // A saúde da conta mora na Visão geral, logo abaixo do topo.
  [ESTADOS.VER_SAUDE]: { chave: 'VER_O_QUE_FAZER', aba: 'visao-geral' },
  // A saúde não abriu: o botão pergunta de novo, ali mesmo. Qualquer pessoa pode.
  [ESTADOS.SAUDE_SEM_RESPOSTA]: { chave: 'CONFERIR_DE_NOVO', livre: true },
};

// #3776: o cartão diz a quem pedir quando há o que fazer e quem olha não pode fazer. A tela do canal usa isso para o
// aviso de quem só vê não repetir o mesmo nome logo abaixo.
export const pedeQuemResolve = ({ estado, podeConectar, podeEntrar }) => {
  const acao = ACOES[estado];
  if (!acao || acao.livre) return false;
  return !(estado === ESTADOS.PEDE_LOGIN ? podeEntrar : podeConectar);
};

// `alvo` é uma função que devolve { caixa, estado, podeConectar, podeEntrar, agora }.
export const useConsertoDoCanal = alvo => {
  const { t, locale } = useI18n();

  const plataforma = computed(() => {
    const chave = plataformaDoLogin(alvo().caixa);
    return chave === 'CONTA'
      ? ''
      : t(`CANAIS_DE_ATENDIMENTO.PLATAFORMA.${chave}`);
  });

  const frase = computed(() => {
    const { caixa, estado, agora } = alvo();
    const quando = haQuantoTempo(caixa.waha_desconectada_desde, {
      locale: locale?.value,
      agora,
    });
    const params = { quando, plataforma: plataforma.value };
    const com = (chave, semQuando) =>
      t(`CANAIS_DE_ATENDIMENTO.CARTAO.${quando ? chave : semQuando}`, params);
    switch (estado) {
      case ESTADOS.CAIU:
        return com('CAIU', 'CAIU_SEM_QUANDO');
      case ESTADOS.EM_CONSERTO:
        return com('EM_CONSERTO', 'EM_CONSERTO_SEM_QUANDO');
      case ESTADOS.NUNCA_CONECTOU:
        return t('CANAIS_DE_ATENDIMENTO.CARTAO.NUNCA_CONECTOU');
      case ESTADOS.BLOQUEADO:
        return t('CANAIS_DE_ATENDIMENTO.CARTAO.BLOQUEADO');
      case ESTADOS.OUTRO_NUMERO:
        return t('CANAIS_DE_ATENDIMENTO.CARTAO.OUTRO_NUMERO');
      case ESTADOS.EMAIL_PARADO:
        return t('CANAIS_DE_ATENDIMENTO.CARTAO.EMAIL_PARADO');
      case ESTADOS.EMAIL_NAO_SAI:
        return t('CANAIS_DE_ATENDIMENTO.CARTAO.EMAIL_NAO_SAI');
      case ESTADOS.VER_SAUDE:
        return t('CANAIS_DE_ATENDIMENTO.CARTAO.VER_SAUDE');
      case ESTADOS.SAUDE_SEM_RESPOSTA:
        return t('CANAIS_DE_ATENDIMENTO.CARTAO.SAUDE_SEM_RESPOSTA');
      case ESTADOS.PEDE_LOGIN:
        return plataforma.value
          ? t('CANAIS_DE_ATENDIMENTO.CARTAO.PEDE_LOGIN', params)
          : t('CANAIS_DE_ATENDIMENTO.CARTAO.PEDE_LOGIN_CONTA');
      default:
        return '';
    }
  });

  const acao = computed(() => ACOES[alvo().estado] || null);
  const temPermissao = computed(() => {
    const { estado, podeConectar, podeEntrar } = alvo();
    if (ACOES[estado]?.livre) return true;
    return estado === ESTADOS.PEDE_LOGIN ? podeEntrar : podeConectar;
  });
  const rotulo = computed(() => {
    if (!acao.value) return '';
    if (acao.value.chave === 'ENTRAR' && !plataforma.value)
      return t('CANAIS_DE_ATENDIMENTO.CARTAO.ENTRAR_DE_NOVO');
    return t(`CANAIS_DE_ATENDIMENTO.CARTAO.${acao.value.chave}`, {
      plataforma: plataforma.value,
    });
  });
  const destino = computed(() => ({
    name: 'settings_inbox_show',
    params: {
      inboxId: alvo().caixa.id,
      ...(acao.value?.aba ? { tab: acao.value.aba } : {}),
    },
  }));
  // O que dá para resolver agora, por quem está olhando: null quando não há botão.
  const conserto = computed(() =>
    acao.value && temPermissao.value
      ? { rotulo: rotulo.value, destino: destino.value }
      : null
  );

  return { frase, acao, temPermissao, rotulo, destino, conserto };
};
