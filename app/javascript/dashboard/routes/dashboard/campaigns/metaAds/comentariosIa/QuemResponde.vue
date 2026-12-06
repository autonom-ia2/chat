<script setup>
import { computed, nextTick, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { usePermissionGranted } from 'dashboard/composables/useCanManage';
import { usePermissoesDaJornada } from 'dashboard/routes/dashboard/autonomia/agentes/composables/usePermissoesDaJornada';
import { CRM_AI_INTEGRATION_ID } from 'dashboard/helper/crmAiKey';
import Button from 'dashboard/components-next/button/Button.vue';
import ChoiceSelect from 'dashboard/components-next/choice-select/ChoiceSelect.vue';
import SabeDoAgente from './SabeDoAgente.vue';
import {
  CRIAR,
  NOMES,
  RELIGA_NA_PAGINA,
  comEscolhido,
  daParaEscolher,
  frasesDeQuemResponde,
  mesmaSituacao,
  podeSeguir,
  semNinguem,
  trava,
} from './quemResponde';

// Quem escreve as respostas, uma vez só, embaixo das escolhas do primeiro passo. A pessoa pode trocar por outro agente
// ou criar um que só cuida dos comentários, sem mexer em quem atende o direct.
const props = defineProps({
  redes: { type: Array, required: true },
  // Os agentes da conta que podem responder: [{ id, name, atende_direct }].
  agentes: { type: Array, default: () => [] },
  noComentario: { type: Boolean, default: false },
  noPrivado: { type: Boolean, default: false },
  // A Meta já deixa mandar o privado em alguma rede.
  privadoLiberado: { type: Boolean, default: true },
  // O agente que acabou de ser criado, na volta da criação.
  criado: { type: Number, default: null },
  // #3442: para "Mudar o que o agente sabe" (SabeDoAgente).
  onde: { type: String, default: 'post' },
  comArquivo: { type: Boolean, default: false },
});
const emit = defineEmits(['criar', 'soPrivado', 'soDeste']);
const escolhido = defineModel({ type: Number, default: null });

const { t } = useI18n();
const KEY = 'META_ADS_COMMENTS_AI.QUEM';

// Criar e abrir agentes é de quem mexe em Agentes, que pode não ser quem cuida dos comentários.
const podeCriar = usePermissionGranted('autonomia_manage');
const podeVer = usePermissionGranted('autonomia_view');
const podeAbrir = computed(() => podeVer.value || podeCriar.value);

const atuais = computed(() =>
  comEscolhido(props.redes, props.agentes, escolhido.value)
);
const travada = computed(() =>
  atuais.value.some(rede => trava(rede, props.noComentario))
);
const iguais = computed(() => mesmaSituacao(atuais.value));
const falta = computed(() => semNinguem(atuais.value));
const acabouDeCriar = computed(
  () => props.criado !== null && props.criado === escolhido.value
);

const linhas = computed(() =>
  frasesDeQuemResponde(t, atuais.value, {
    noComentario: props.noComentario,
    noPrivado: props.noPrivado,
    privadoLiberado: props.privadoLiberado,
    podeAbrir: podeAbrir.value,
  })
);
const titulo = computed(() => {
  if (acabouDeCriar.value) return t(`${KEY}.CREATED_TITLE`);
  return falta.value && props.noComentario ? t(`${KEY}.TITLE`) : '';
});
const icone = computed(() => {
  if (travada.value) return 'i-lucide-triangle-alert text-n-amber-11';
  return acabouDeCriar.value
    ? 'i-lucide-circle-check text-n-teal-11'
    : 'i-lucide-bot text-n-slate-11';
});

const dica = agente => {
  if (agente.atende_direct) return t(`${KEY}.HINT_DIRECT`);
  return agente.so_comentarios ? t(`${KEY}.HINT_COMMENTS`) : undefined;
};
const opcoes = computed(() => [
  ...props.agentes.map(agente => ({
    value: agente.id,
    label: agente.name,
    hint: dica(agente),
  })),
  ...(podeCriar.value ? [{ value: CRIAR, label: t(`${KEY}.CREATE`) }] : []),
]);
// Com dois agentes diferentes, nenhum é o atual: a lista abre sem marca.
const atual = computed(() =>
  iguais.value ? (atuais.value[0].agente?.id ?? '') : ''
);
const escolhendo = ref(false);
const lista = ref(null);
const abrir = async () => {
  escolhendo.value = true;
  await nextTick();
  lista.value?.abrir();
};
const raiz = ref(null);
const escolher = async valor => {
  escolhendo.value = false;
  if (valor === CRIAR) {
    emit('criar');
    return;
  }
  escolhido.value = valor;
  // A lista some: o foco volta para o botão que a abriu.
  await nextTick();
  raiz.value?.querySelector('[data-acao="trocar"]')?.focus();
};

// O que a pessoa pode fazer daqui. Azul só quando, sem isso, o passo não segue.
const router = useRouter();
const { accountScopedRoute } = useAccount();
const { isAdmin } = useAdmin();
const { podeConectarCanal } = usePermissoesDaJornada();
const ir = (nome, params) => router.push(accountScopedRoute(nome, params));
const semChave = computed(() => atuais.value[0].motivo === 'sem_chave');
const semCaixa = computed(() =>
  atuais.value.filter(rede =>
    ['sem_caixa', 'outra_conta'].includes(rede.motivo)
  )
);
const pedirAQuemCuida = computed(
  () =>
    (semChave.value && !isAdmin.value) ||
    (semCaixa.value.length > 0 && !podeConectarCanal.value)
);
const segue = computed(() => podeSeguir(atuais.value, props.noComentario));
// #3442: o agente escolhido responde: dá para ver e mudar o que ele sabe ali mesmo.
const quemSabe = computed(() =>
  segue.value && iguais.value && !escolhendo.value
    ? atuais.value[0]?.agente
    : null
);
const paraConectar = () => {
  if (semChave.value && isAdmin.value)
    return [
      {
        key: 'chave',
        label: t(`${KEY}.CONNECT_KEY`),
        acao: () =>
          ir('settings_applications_integration', {
            integration_id: CRM_AI_INTEGRATION_ID,
          }),
      },
    ];
  if (!podeConectarCanal.value) return [];
  return semCaixa.value.map(rede => ({
    key: `caixa-${rede.network}`,
    label: t(`${KEY}.CONNECT`, { rede: NOMES[rede.network] }),
    acao: () => ir('settings_inbox_new'),
  }));
};
// Sem agente para escolher e sem poder criar: só resta pedir, ou seguir sem o comentário.
const soPedindo = computed(
  () =>
    !segue.value &&
    !podeCriar.value &&
    !props.agentes.length &&
    daParaEscolher(props.redes)
);
const paraEscolher = () => {
  if (!daParaEscolher(props.redes) || escolhendo.value) return [];
  const criar = podeCriar.value
    ? [{ key: 'criar', label: t(`${KEY}.CREATE`), acao: () => emit('criar') }]
    : [];
  if (segue.value && falta.value)
    return props.agentes.length
      ? [{ key: 'escolher', label: t(`${KEY}.CHOOSE`), acao: abrir }]
      : [];
  if (segue.value)
    return [
      {
        key: 'trocar',
        label: t(`${KEY}.CHANGE`),
        icon: 'i-lucide-repeat',
        acao: abrir,
      },
    ];
  if (!props.agentes.length) return criar;
  return falta.value
    ? [...criar, { key: 'escolher', label: t(`${KEY}.CHOOSE`), acao: abrir }]
    : [
        {
          key: 'trocar',
          label: t(`${KEY}.CHOOSE_OTHER`),
          icon: 'i-lucide-repeat',
          acao: abrir,
        },
      ];
};
const paraAbrir = () => {
  const [rede] = atuais.value;
  if (
    !podeAbrir.value ||
    !iguais.value ||
    !RELIGA_NA_PAGINA.includes(rede.motivo)
  )
    return [];
  return [
    {
      key: 'abrir',
      label: t(`${KEY}.OPEN`, { name: rede.agente.name }),
      acao: () => ir('autonomia_agent_panel', { agentId: rede.agente.id }),
    },
  ];
};
const soNoPrivado = () =>
  props.noComentario &&
  props.privadoLiberado &&
  (atuais.value[0].motivo === 'agentes_desligados' || soPedindo.value)
    ? [
        {
          key: 'so-privado',
          label: t(`${KEY}.ONLY_PRIVATE`),
          acao: () => emit('soPrivado'),
        },
      ]
    : [];
// Sem outro agente para escolher, o caminho mais curto é religar o que já existe.
const doAgente = () =>
  props.agentes.length
    ? [...paraEscolher(), ...paraAbrir()]
    : [...paraAbrir(), ...paraEscolher()];
const botoes = computed(() =>
  [...paraConectar(), ...doAgente(), ...soNoPrivado()].map((botao, lugar) => ({
    ...botao,
    azul: !segue.value && lugar === 0,
  }))
);
</script>

<template>
  <div
    ref="raiz"
    data-ia-quem
    role="status"
    class="flex flex-col gap-3 rounded-xl p-4 ring-1 ring-inset sm:flex-row sm:flex-wrap sm:items-center"
    :class="
      travada ? 'bg-n-amber-2 ring-n-amber-6' : 'bg-n-alpha-1 ring-n-weak'
    "
  >
    <div class="flex min-w-0 items-start gap-3 sm:flex-1 sm:basis-72">
      <span class="mt-0.5 size-5 shrink-0" :class="icone" aria-hidden="true" />
      <div class="flex min-w-0 flex-col gap-0.5">
        <p
          v-if="titulo"
          class="m-0 text-base font-semibold leading-6 text-n-slate-12"
        >
          {{ titulo }}
        </p>
        <p
          v-for="linha in linhas"
          :key="linha"
          class="m-0 text-sm leading-6 text-n-slate-12"
        >
          {{ linha }}
        </p>
        <p v-if="pedirAQuemCuida" class="m-0 text-sm leading-6 text-n-slate-12">
          {{ $t(`${KEY}.ASK_ADMIN`) }}
        </p>
        <p
          v-if="soPedindo && falta"
          data-ia-quem-pedir
          class="m-0 text-sm leading-6 text-n-slate-12"
        >
          {{ $t(`${KEY}.ASK`) }}
        </p>
      </div>
    </div>
    <div v-if="escolhendo" class="flex w-full flex-col gap-2 sm:w-72">
      <p
        v-if="redes.length > 1"
        class="m-0 text-sm font-medium leading-6 text-n-slate-12"
      >
        {{ $t(`${KEY}.BOTH`) }}
      </p>
      <ChoiceSelect
        ref="lista"
        data-ia-quem-lista
        variante="campo"
        :model-value="atual"
        :options="opcoes"
        :aria-label="$t(`${KEY}.TITLE`)"
        :placeholder="$t(`${KEY}.CHOOSE`)"
        @change="escolher"
      />
    </div>
    <div
      v-if="botoes.length || quemSabe"
      class="flex flex-col gap-2 sm:flex-row"
    >
      <Button
        v-for="botao in botoes"
        :key="botao.key"
        type="button"
        data-ia-quem-botao
        :data-acao="botao.key"
        class="!min-h-11 justify-center"
        :color="botao.azul ? 'blue' : 'slate'"
        :variant="botao.azul ? 'solid' : 'faded'"
        :label="botao.label"
        :icon="botao.icon"
        @click="botao.acao"
      />
      <SabeDoAgente
        v-if="quemSabe"
        :agente="quemSabe"
        em-botao
        :onde="onde"
        :com-arquivo="comArquivo"
        @so-deste="emit('soDeste')"
      />
    </div>
  </div>
</template>
