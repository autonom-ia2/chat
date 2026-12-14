<script setup>
// #3669 — "Como as conversas são divididas": a chave da divisão automática e, onde ele existe hoje, o máximo de
// conversas por pessoa (Enterprise sem a atribuição v2). Com a atribuição v2, o limite e a ordem moram na regra
// (política) de Atribuição: aqui só se lê qual regra vale, e o link leva até lá (A11; vincular a caixa a uma regra é
// da tela de Atribuição, que já faz isso). As escolhas salvam na hora, com Desfazer.
import { computed, onMounted, ref, shallowRef, useId, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { useConfig } from 'dashboard/composables/useConfig';
import assignmentPoliciesAPI from 'dashboard/api/assignmentPolicies';
import { usePodeAbrir } from 'dashboard/components-next/sidebar/fork/usePodeAbrir';
import LinhaQueAbre from './LinhaQueAbre.vue';
import ChaveDaParte from './ChaveDaParte.vue';
import SalvoDesfazer from './SalvoDesfazer.vue';
import NaoSalvou from './NaoSalvou.vue';
import { useSalvarNaHora } from './useSalvarNaHora';

const props = defineProps({
  inbox: { type: Object, required: true },
  podeMudar: { type: Boolean, default: false },
});

const { t } = useI18n();
const td = (chave, valores) =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`CANAIS_DE_ATENDIMENTO.CANAL.QUEM_ATENDE.DIVISAO.${chave}`, valores);

const store = useStore();
const conta = useMapGetter('getCurrentAccountId');
const temFlag = useMapGetter('accounts/isFeatureEnabledonAccount');
const { isEnterprise } = useConfig();
const { podeAbrir } = usePodeAbrir();
const id = useId();

const comV2 = computed(() => temFlag.value(conta.value, 'assignment_v2'));
const comRegras = computed(
  () => comV2.value && temFlag.value(conta.value, 'advanced_assignment')
);

const LIMITE_MAXIMO = 999;
const ligada = ref(Boolean(props.inbox.enable_auto_assignment));
const limite = ref(
  props.inbox.auto_assignment_config?.max_assignment_limit || null
);
const mostraLimite = computed(
  () => ligada.value && isEnterprise && !comV2.value
);

// A caixa guarda a chave e o limite juntos; o servidor recebe sempre os dois, como a aba de antes.
const enviar = async ({ ligar, maximo }) => {
  await store.dispatch('inboxes/updateInbox', {
    id: props.inbox.id,
    formData: false,
    enable_auto_assignment: ligar,
    ...(isEnterprise && !comV2.value
      ? { auto_assignment_config: { max_assignment_limit: maximo } }
      : {}),
  });
};
const salvos = ref({ ligar: ligada.value, maximo: limite.value });

// Chave e limite vão no mesmo pedido: uma gravação de cada vez, e cada uma monta o pedido com o que já está salvo
// quando sai. Sem isso, mudar os dois juntos mandaria dois pedidos com valores velhos, e o último desfaria o outro.
let fila = Promise.resolve();
const gravarNaCaixa = mudanca => {
  const vez = fila.then(async () => {
    const novo = { ...salvos.value, ...mudanca };
    await enviar(novo);
    salvos.value = novo;
  });
  fila = vez.catch(() => {});
  return vez;
};

const daChave = useSalvarNaHora({
  lerAtual: () => salvos.value.ligar,
  gravar: ligar => gravarNaCaixa({ ligar }),
});
const doLimite = useSalvarNaHora({
  lerAtual: () => salvos.value.maximo,
  gravar: maximo => gravarNaCaixa({ maximo }),
});

// A tela mostra o que está salvo quando nada mais espera e nada falhou. Assim a resposta de um pedido antigo não volta
// a chave ou o contador para trás enquanto a escolha seguinte está na fila, e Desfazer aparece na tela.
watch(
  () => [daChave.esperando.value || daChave.falhou.value, salvos.value.ligar],
  ([ocupada, salvo]) => {
    if (!ocupada) ligada.value = salvo;
  }
);
watch(
  () => [
    doLimite.esperando.value || doLimite.falhou.value,
    salvos.value.maximo,
  ],
  ([ocupado, salvo]) => {
    if (!ocupado) limite.value = salvo;
  }
);

// O "Salvo · Desfazer" do cartão fala da última mudança, seja a chave ou o limite.
const ultimo = shallowRef(daChave);
const ligar = valor => {
  ultimo.value = daChave;
  ligada.value = valor;
  daChave.mudar(valor);
};
// Sem limite (vazio) fica antes do 1: o "−" no 1 tira o limite, o "+" sem limite começa no 1.
const mudarLimite = passo => {
  const atual = limite.value || 0;
  ultimo.value = doLimite;
  const novo = Math.min(Math.max(atual + passo, 0), LIMITE_MAXIMO) || null;
  limite.value = novo;
  doLimite.mudar(novo);
};

// Qual regra de Atribuição vale para este canal (só leitura aqui).
const regra = ref(null);
const lendoRegra = ref(false);
onMounted(async () => {
  if (!comRegras.value) return;
  lendoRegra.value = true;
  try {
    const { data } = await assignmentPoliciesAPI.getInboxPolicy(props.inbox.id);
    regra.value = data;
  } catch {
    regra.value = null;
  } finally {
    lendoRegra.value = false;
  }
});
// Frases da regra na língua da tela, não os rótulos técnicos da Atribuição.
const PRIORIDADE = {
  earliest_created: 'REGRA.PRIORIDADE.EARLIEST_CREATED',
  longest_waiting: 'REGRA.PRIORIDADE.LONGEST_WAITING',
};
const ORDEM = {
  round_robin: 'REGRA.ORDEM.ROUND_ROBIN',
  balanced: 'REGRA.ORDEM.BALANCED',
};
const regraEmUso = computed(() => {
  if (!comV2.value || !ligada.value || lendoRegra.value) return null;
  if (regra.value) {
    return {
      titulo: td('REGRA.NOME', { nome: regra.value.name }),
      itens: [
        PRIORIDADE[regra.value.conversation_priority],
        ORDEM[regra.value.assignment_order],
      ]
        .filter(Boolean)
        .map(chave => td(chave)),
    };
  }
  return {
    titulo: td('REGRA.PADRAO'),
    itens: [td(PRIORIDADE.earliest_created), td(ORDEM.round_robin)],
  };
});

const rotaDaAtribuicao = { name: 'assignment_policy_index' };
const podeAbrirAtribuicao = computed(() => podeAbrir(rotaDaAtribuicao));

// Um aviso só para o cartão: a última gravação que falhou.
const falhou = computed(() => daChave.falhou.value || doLimite.falhou.value);

// O resumo da linha fechada: ligada ou não, e o limite quando há.
const resumo = computed(() => {
  if (!ligada.value) return td('RESUMO.DESLIGADA');
  if (mostraLimite.value && limite.value) {
    return td('RESUMO.LIGADA_LIMITE', { n: limite.value });
  }
  return td('RESUMO.LIGADA');
});
const tentar = () => {
  if (daChave.falhou.value) daChave.tentar();
  if (doLimite.falhou.value) doLimite.tentar();
};
</script>

<template>
  <LinhaQueAbre
    data-divisao
    :titulo="td('TITULO')"
    :resumo="resumo"
    resumo-so-fechada
    :presa="falhou"
  >
    <div class="flex flex-col divide-y divide-n-weak">
      <div class="flex items-start justify-between gap-4 pb-4">
        <div class="flex flex-col gap-1">
          <p
            :id="`${id}-chave`"
            class="m-0 text-base font-semibold text-n-slate-12"
          >
            {{ td('SOZINHO') }}
          </p>
          <p :id="`${id}-chave-texto`" class="m-0 text-sm text-n-slate-11">
            {{ td('SOZINHO_TEXTO') }}
          </p>
          <!-- No celular, a palavra da chave travada vai numa linha própria: ao lado dela, espremeria o texto. -->
          <p
            v-if="!podeMudar"
            data-estado-da-chave-celular
            class="m-0 text-sm font-semibold text-n-slate-12 sm:hidden"
            aria-hidden="true"
          >
            {{
              ligada
                ? $t('CANAIS_DE_ATENDIMENTO.CANAL.QUEM_ATENDE.LIGADA')
                : $t('CANAIS_DE_ATENDIMENTO.CANAL.QUEM_ATENDE.DESLIGADA')
            }}
          </p>
        </div>
        <ChaveDaParte
          data-dividir-sozinho
          :ligada="ligada"
          :rotulo-id="`${id}-chave`"
          :texto-id="`${id}-chave-texto`"
          :travada="!podeMudar"
          :palavra-no-celular="false"
          @update:ligada="ligar"
        />
      </div>

      <div
        v-if="mostraLimite"
        data-maximo
        class="flex flex-col gap-3 pt-4 sm:flex-row sm:items-center sm:justify-between"
      >
        <div class="flex flex-col gap-1">
          <p
            :id="`${id}-maximo`"
            class="m-0 text-base font-semibold text-n-slate-12"
          >
            {{ td('MAXIMO') }}
          </p>
          <p class="m-0 text-sm text-n-slate-11">{{ td('MAXIMO_TEXTO') }}</p>
        </div>
        <div
          role="group"
          :aria-labelledby="`${id}-maximo`"
          class="flex items-center self-start overflow-hidden rounded-xl ring-1 ring-inset ring-n-slate-7 shrink-0 sm:self-auto"
        >
          <button
            type="button"
            data-menos
            :disabled="!podeMudar || !limite"
            :aria-label="td('MENOS')"
            class="grid size-11 place-items-center text-n-slate-12 hover:bg-n-alpha-2 disabled:text-n-slate-9 disabled:hover:bg-transparent focus-visible:outline focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-n-blue-11"
            @click="mudarLimite(-1)"
          >
            <span class="i-lucide-minus size-4" aria-hidden="true" />
          </button>
          <output
            data-valor
            aria-live="polite"
            class="px-3 text-base font-semibold text-center border-x border-n-weak min-w-24 text-n-slate-12 tabular-nums"
          >
            {{ limite || td('SEM_LIMITE') }}
          </output>
          <button
            type="button"
            data-mais
            :disabled="!podeMudar || limite >= LIMITE_MAXIMO"
            :aria-label="td('MAIS')"
            class="grid size-11 place-items-center text-n-slate-12 hover:bg-n-alpha-2 disabled:text-n-slate-9 disabled:hover:bg-transparent focus-visible:outline focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-n-blue-11"
            @click="mudarLimite(1)"
          >
            <span class="i-lucide-plus size-4" aria-hidden="true" />
          </button>
        </div>
      </div>

      <div v-if="regraEmUso" data-regra class="flex flex-col gap-1 pt-4">
        <p class="m-0 text-base font-semibold text-n-slate-12">
          {{ regraEmUso.titulo }}
        </p>
        <p class="m-0 text-sm text-n-slate-11">
          {{ regraEmUso.itens.join(' · ') }}
        </p>
      </div>
    </div>

    <NaoSalvou
      v-if="falhou"
      :caixa="inbox"
      :salvando="daChave.ocupado.value || doLimite.ocupado.value"
      @tentar="tentar"
    />
    <SalvoDesfazer
      v-else-if="podeMudar"
      :estado="ultimo.estado.value"
      :desfazendo="ultimo.ocupado.value"
      @desfazer="ultimo.desfazer"
    />

    <p v-if="comV2" data-onde-fica class="m-0 text-sm text-n-slate-11">
      {{ td('ONDE_FICA') }}
      <router-link
        v-if="podeAbrirAtribuicao"
        :to="rotaDaAtribuicao"
        data-abrir-atribuicao
        class="font-semibold underline rounded text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
      >
        {{ td('ATRIBUICAO') }}
      </router-link>
      <template v-else>{{ td('ATRIBUICAO_SEM_LINK') }}</template>
    </p>
  </LinhaQueAbre>
</template>
