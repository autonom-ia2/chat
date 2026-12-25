import { computed, nextTick, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import AutonomiaPassagemAPI from 'dashboard/api/autonomia/passagem';

export const EQUIPE = 'equipe';
// Quem recebe hoje e não é uma pessoa da lista (um agente de IA): aparece marcado, e salvar sem trocar não o tira.
export const ATUAL = 'atual';

// #4229 — a tela só diz que o agente passa a conversa quando isso acontece de verdade (`passa`). Quando não acontece,
// convida a escolher quem recebe, ali mesmo. Sem leitura (carregando, ou falhou), nem a frase nem o convite.
// `focar`: o id do título que recebe o foco depois de salvar (o botão do convite some).
export function usePassagemDoAgente(agenteId, { nome, focar }) {
  const { t } = useI18n();
  const NS = 'AGENTS.JORNADA.PASSAGEM';
  const euId = useMapGetter('getCurrentUserID');
  const leitura = ref(null);
  const aberta = ref(false);
  const salvando = ref(false);
  const falhou = ref(false);

  let lido = null;
  const carregar = async () => {
    const id = agenteId.value;
    if (!id) return;
    // A página é a mesma ao ir de um agente para outro: não mostra o de antes enquanto lê.
    if (lido !== id) {
      leitura.value = null;
      aberta.value = false;
    }
    lido = id;
    try {
      const { data } = await AutonomiaPassagemAPI.ler(id);
      if (agenteId.value === id) leitura.value = data;
    } catch {
      if (agenteId.value === id) {
        leitura.value = null;
        aberta.value = false;
      }
    }
  };

  const passa = computed(() => leitura.value?.passa === true);
  const podeEscolher = computed(() => leitura.value?.pode_escolher === true);
  const convida = computed(() => leitura.value?.passa === false);

  const nomeDe = pessoa =>
    pessoa.id === euId.value ? t(`${NS}.VOCE`) : pessoa.name;
  const quem = computed(() => {
    const pessoa = leitura.value?.quem;
    return pessoa ? nomeDe(pessoa) : t(`${NS}.EQUIPE`);
  });
  // No meio da frase: "passa a conversa para você".
  const frase = computed(() => {
    if (!passa.value) return '';
    const pessoa = leitura.value.quem;
    if (!pessoa) return t(`${NS}.FRASE_EQUIPE`, { nome: nome.value });
    return pessoa.id === euId.value
      ? t(`${NS}.FRASE_VOCE`, { nome: nome.value })
      : t(`${NS}.FRASE`, { nome: nome.value, quem: pessoa.name });
  });

  // Só parte dos canais passa: os canais em que ninguém é avisado.
  const semAviso = computed(() => leitura.value?.sem_aviso || []);

  const agenteDeIa = computed(() => {
    const atual = leitura.value?.quem;
    return atual && !atual.id ? atual.name : '';
  });
  // Uma pessoa só: "alguém da equipe" seria ela mesma.
  const opcoes = computed(() => {
    const pessoas = leitura.value?.pessoas || [];
    const eu = pessoas.filter(({ id }) => id === euId.value);
    const outras = pessoas.filter(({ id }) => id !== euId.value);
    const equipe =
      leitura.value?.equipe && pessoas.length !== 1
        ? [
            {
              valor: EQUIPE,
              titulo: t(`${NS}.EQUIPE`),
              texto: t(`${NS}.EQUIPE_TEXTO`),
            },
          ]
        : [];
    return [
      ...(agenteDeIa.value ? [{ valor: ATUAL, titulo: agenteDeIa.value }] : []),
      ...equipe,
      ...[...eu, ...outras].map(pessoa => ({
        valor: pessoa.id,
        titulo: nomeDe(pessoa),
      })),
    ];
  });
  const inicial = computed(() => {
    const id = agenteDeIa.value ? ATUAL : leitura.value?.quem?.id;
    const naLista = opcoes.value.some(({ valor }) => valor === id);
    return naLista ? id : opcoes.value[0]?.valor;
  });

  const abrir = () => {
    falhou.value = false;
    aberta.value = true;
  };
  const fechar = () => {
    aberta.value = false;
  };

  const salvar = async escolha => {
    if (salvando.value) return;
    if (escolha === ATUAL && passa.value) {
      fechar();
      return;
    }
    const id = agenteId.value;
    salvando.value = true;
    falhou.value = false;
    try {
      const { data } =
        escolha === ATUAL
          ? await AutonomiaPassagemAPI.manter(id)
          : await AutonomiaPassagemAPI.escolher(
              id,
              escolha === EQUIPE ? null : escolha
            );
      if (agenteId.value !== id) return;
      leitura.value = data;
      fechar();
      useAlert(t(`${NS}.SALVO`));
      await nextTick();
      document.getElementById(focar)?.focus();
    } catch {
      falhou.value = agenteId.value === id;
    } finally {
      salvando.value = false;
    }
  };

  return {
    leitura,
    carregar,
    passa,
    convida,
    semAviso,
    podeEscolher,
    quem,
    frase,
    opcoes,
    inicial,
    aberta,
    abrir,
    fechar,
    salvando,
    falhou,
    salvar,
  };
}
