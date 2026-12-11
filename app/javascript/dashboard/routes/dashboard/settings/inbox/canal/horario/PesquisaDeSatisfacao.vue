<script setup>
// #3669 (esboços 03 e 19) — a pesquisa de satisfação (o CSAT de sempre) como uma mensagem automática: a chave salva na
// hora, o balão mostra o que o cliente vê no canal dele (carinhas ou estrelas no chat do site, o botão do modelo no
// WhatsApp oficial, o link nos outros) e "Editar a mensagem" abre o texto, o jeito de responder e em quais conversas
// perguntar. Os padrões vão em português, nunca os do Chatwoot em inglês.
// WhatsApp oficial e WhatsApp da Twilio: a pergunta é um modelo que a Meta aprova antes. Ligar sem modelo (ou com o
// recusado) manda o modelo primeiro; mudar o texto manda de novo. O aviso embaixo diz em que pé a Meta está.
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { CSAT_DISPLAY_TYPES } from 'shared/constants/messages';
import ChoiceSelect from 'dashboard/components-next/choice-select/ChoiceSelect.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import MensagemAutomatica from './MensagemAutomatica.vue';
import {
  JEITO_DA_PESQUISA,
  SITUACAO_DO_MODELO,
  jeitoDaPesquisa,
  situacaoDoModelo,
} from './mensagensDoCanal';

const props = defineProps({
  caixa: { type: Object, required: true },
  podeMudar: { type: Boolean, default: false },
  // salvar(campos, { onde, desfazer, texto, antes }) → Promise<boolean>
  salvar: { type: Function, required: true },
});

const { t } = useI18n();
const store = useStore();
const etiquetas = useMapGetter('labels/getLabels');
const NS = 'HORARIO_DO_CANAL.PARTE.PESQUISA';

const jeito = computed(() => jeitoDaPesquisa(props.caixa));
const doModelo = computed(() => jeito.value === JEITO_DA_PESQUISA.MODELO);
const config = computed(() => props.caixa?.csat_config || {});
const ligada = computed(() => Boolean(props.caixa?.csat_survey_enabled));
const padrao = computed(() => t(`${NS}.PADRAO`));
const botaoPadrao = computed(() => t(`${NS}.BOTAO_PADRAO`));
// Modelo que já está na Meta continua no idioma dele; o novo vai em português.
const idioma = computed(
  () => config.value.template?.language || config.value.language || 'pt_BR'
);

// Leitura do modelo na Meta: null enquanto lê, { erro: true } quando não deu.
const leitura = ref(null);
const situacao = computed(() =>
  leitura.value && !leitura.value.erro ? situacaoDoModelo(leitura.value) : null
);
const lerModelo = async () => {
  if (!doModelo.value) return;
  leitura.value = null;
  try {
    leitura.value = await store.dispatch('inboxes/getCSATTemplateStatus', {
      inboxId: props.caixa.id,
    });
  } catch {
    leitura.value = { erro: true };
  }
};
onMounted(() => {
  lerModelo();
  if (!etiquetas.value?.length) store.dispatch('labels/get');
});

// O que vai na edição, além do texto.
const jeitoDeResponder = ref(CSAT_DISPLAY_TYPES.EMOJI);
const textoDoBotao = ref('');
const quando = ref('todas');
const escolhidas = ref([]);
const editando = ref(false);
const aoEditar = valor => {
  editando.value = valor;
  if (!valor) return;
  jeitoDeResponder.value =
    config.value.display_type || CSAT_DISPLAY_TYPES.EMOJI;
  textoDoBotao.value = config.value.button_text || botaoPadrao.value;
  const regras = config.value.survey_rules || {};
  escolhidas.value = [...(regras.values || [])];
  quando.value = escolhidas.value.length
    ? regras.operator || 'contains'
    : 'todas';
};

const noBalao = computed(() =>
  editando.value
    ? { jeito: jeitoDeResponder.value, botao: textoDoBotao.value }
    : {
        jeito: config.value.display_type || CSAT_DISPLAY_TYPES.EMOJI,
        botao: config.value.button_text || botaoPadrao.value,
      }
);
const enderecoDoLink = computed(
  () => `${window.location.host}/survey/responses/…`
);

const opcoesDeJeito = computed(() => [
  { value: CSAT_DISPLAY_TYPES.EMOJI, label: t(`${NS}.JEITO.EMOJI`) },
  { value: CSAT_DISPLAY_TYPES.STAR, label: t(`${NS}.JEITO.STAR`) },
]);
const opcoesDeQuando = computed(() => [
  { value: 'todas', label: t(`${NS}.QUANDO.TODAS`) },
  { value: 'contains', label: t(`${NS}.QUANDO.COM`) },
  { value: 'does_not_contain', label: t(`${NS}.QUANDO.SEM`) },
]);
const opcoesDeEtiqueta = computed(() =>
  (etiquetas.value || [])
    .map(({ title }) => ({ value: title, label: title }))
    .filter(({ value }) => !escolhidas.value.includes(value))
);
const adicionarEtiqueta = titulo => {
  if (titulo && !escolhidas.value.includes(titulo)) {
    escolhidas.value = [...escolhidas.value, titulo];
  }
};
const tirarEtiqueta = titulo => {
  escolhidas.value = escolhidas.value.filter(item => item !== titulo);
};

// Em quais conversas pergunta, como está gravado (aparece também para quem só vê).
const resumoDoQuando = computed(() => {
  const regras = config.value.survey_rules || {};
  const valores = regras.values || [];
  if (!valores.length) return t(`${NS}.RESUMO.TODAS`);
  const lista = valores.join(', ');
  return regras.operator === 'does_not_contain'
    ? t(`${NS}.RESUMO.SEM`, { etiquetas: lista })
    : t(`${NS}.RESUMO.COM`, { etiquetas: lista });
});

// Manda o modelo para a Meta e devolve o que gravar em csat_config.template (formato de cada provedor).
const mandarModelo = async ({ message, button_text, language }) => {
  const resposta = await store.dispatch('inboxes/createCSATTemplate', {
    inboxId: props.caixa.id,
    template: { message, button_text, language },
  });
  const novo = resposta.template;
  if (props.caixa.channel_type === 'Channel::TwilioSms') {
    return {
      friendly_name: novo.friendly_name,
      content_sid: novo.content_sid,
      language: novo.language,
      status: novo.status,
      created_at: new Date().toISOString(),
    };
  }
  return {
    name: novo.name,
    template_id: novo.template_id,
    language: novo.language,
    status: novo.status,
    created_at: new Date().toISOString(),
  };
};

const configCompleta = mudancas => ({
  display_type: config.value.display_type || CSAT_DISPLAY_TYPES.EMOJI,
  message: config.value.message || padrao.value,
  button_text: config.value.button_text || botaoPadrao.value,
  language: idioma.value,
  survey_rules: config.value.survey_rules || {
    operator: 'contains',
    values: [],
  },
  ...(config.value.template ? { template: config.value.template } : {}),
  ...mudancas,
});

const salvandoChave = ref(false);

// Sem leitura da Meta, vale o que está gravado: sem modelo na caixa, manda um.
const precisaDeModeloNovo = computed(
  () =>
    doModelo.value &&
    ([SITUACAO_DO_MODELO.SEM_MODELO, SITUACAO_DO_MODELO.RECUSADO].includes(
      situacao.value
    ) ||
      (Boolean(leitura.value?.erro) && !config.value.template))
);

// O modelo vai uma vez por salvar: no "Tentar de novo" (a Meta aceitou, mas a caixa não gravou), reusa o que já foi,
// em vez de apagar e criar outro.
const modeloUmaVez = base => {
  let enviado = null;
  return async () => {
    enviado = enviado || (await mandarModelo(base));
    return enviado;
  };
};

// `antes` (a mandar o modelo) roda dentro do salvar: se a Meta recusar, o erro aparece no cartão com Tentar de novo.
const alternar = async novo => {
  salvandoChave.value = true;
  const opcoes = {
    onde: 'pesquisa',
    desfazer: { csat_survey_enabled: !novo },
    texto: novo ? 'LIGOU_PESQUISA' : 'DESLIGOU_PESQUISA',
  };
  if (!novo) {
    await props.salvar({ csat_survey_enabled: false }, opcoes);
  } else if (precisaDeModeloNovo.value) {
    const base = configCompleta();
    const modelo = modeloUmaVez(base);
    await props.salvar(null, {
      ...opcoes,
      antes: async () => ({
        csat_survey_enabled: true,
        csat_config: { ...base, template: await modelo() },
      }),
    });
    lerModelo();
  } else {
    await props.salvar(
      { csat_survey_enabled: true, csat_config: configCompleta() },
      opcoes
    );
  }
  salvandoChave.value = false;
};

const regrasDaEdicao = () => ({
  operator: quando.value === 'todas' ? 'contains' : quando.value,
  values: quando.value === 'todas' ? [] : escolhidas.value,
});

// O texto e os campos da edição salvam juntos. No WhatsApp oficial, texto ou botão novo vai para a Meta analisar.
const salvarTexto = async texto => {
  const mudancas = {
    message: texto,
    display_type: jeitoDeResponder.value,
    button_text: textoDoBotao.value.trim() || botaoPadrao.value,
    survey_rules: regrasDaEdicao(),
  };
  const opcoes = {
    onde: 'pesquisa',
    desfazer: { csat_config: configCompleta() },
    texto: 'SALVOU_PESQUISA',
  };
  // Compara com o que vale hoje (o padrão quando não há texto gravado). Desligada também manda: o modelo é o que vai
  // quando ligar.
  const mudouOModelo =
    doModelo.value &&
    (texto !== (config.value.message || padrao.value) ||
      mudancas.button_text !== (config.value.button_text || botaoPadrao.value));
  if (!mudouOModelo) {
    return props.salvar(
      { csat_config: configCompleta(mudancas) },
      // Desfazer o texto do modelo também mandaria um modelo novo: fica só o salvo.
      doModelo.value ? { ...opcoes, desfazer: null } : opcoes
    );
  }
  const base = configCompleta(mudancas);
  const modelo = modeloUmaVez(base);
  const deu = await props.salvar(null, {
    ...opcoes,
    desfazer: null,
    antes: async () => ({
      csat_config: { ...base, template: await modelo() },
    }),
  });
  lerModelo();
  return deu;
};

const avisoDoModelo = computed(() => {
  if (!doModelo.value) return null;
  if (leitura.value?.erro) return 'SEM_LEITURA';
  if (!situacao.value) return 'LENDO';
  return situacao.value;
});
</script>

<template>
  <MensagemAutomatica
    data-pesquisa
    :titulo="t(`${NS}.TITULO`)"
    :descricao="t(`${NS}.QUANDO_VAI`)"
    :ligada="ligada"
    :texto="config.message || ''"
    :padrao="padrao"
    :pode-mudar="podeMudar"
    :chave-travada="doModelo && avisoDoModelo === 'LENDO'"
    :salvando-chave="salvandoChave"
    :maximo="200"
    :salvar-texto="salvarTexto"
    @alternar="alternar"
    @editando="aoEditar"
  >
    <template #aviso>
      <p class="m-0 text-sm text-n-slate-11" data-resumo-do-quando>
        {{ resumoDoQuando }}
      </p>
      <slot name="aviso" />
    </template>

    <template #balao>
      <p
        v-if="jeito === JEITO_DA_PESQUISA.SITE"
        class="flex gap-2 m-0 text-xl"
        aria-hidden="true"
        data-carinhas
      >
        <template v-if="noBalao.jeito === CSAT_DISPLAY_TYPES.STAR">
          <span v-for="n in 5" :key="n" class="text-n-amber-9">★</span>
        </template>
        <template v-else>
          <span>😞</span><span>😕</span><span>😐</span><span>🙂</span>
          <span>😍</span>
        </template>
      </p>
      <span
        v-else-if="doModelo"
        class="flex items-center justify-center gap-1.5 py-2 -mx-4 -mb-3 text-sm font-semibold border-t text-n-blue-11 border-n-weak"
        data-botao-do-modelo
      >
        <span class="i-lucide-external-link size-4" aria-hidden="true" />
        {{ noBalao.botao }}
      </span>
      <span v-else class="text-sm underline break-all text-n-blue-11" data-link>
        {{ enderecoDoLink }}
      </span>
    </template>

    <template #edicao>
      <div
        v-if="jeito === JEITO_DA_PESQUISA.SITE"
        class="flex flex-col gap-1.5"
      >
        <span class="text-sm font-medium text-n-slate-12">
          {{ t(`${NS}.JEITO.ROTULO`) }}
        </span>
        <div class="w-56">
          <ChoiceSelect
            v-model="jeitoDeResponder"
            data-jeito
            :options="opcoesDeJeito"
            :aria-label="t(`${NS}.JEITO.ROTULO`)"
          />
        </div>
      </div>
      <Input
        v-if="doModelo"
        v-model="textoDoBotao"
        data-texto-do-botao
        :label="t(`${NS}.BOTAO`)"
        :max-length="25"
      />
      <div class="flex flex-col gap-1.5">
        <span class="text-sm font-medium text-n-slate-12">
          {{ t(`${NS}.QUANDO.ROTULO`) }}
        </span>
        <div class="w-full max-w-xs">
          <ChoiceSelect
            v-model="quando"
            data-quando
            :options="opcoesDeQuando"
            :aria-label="t(`${NS}.QUANDO.ROTULO`)"
          />
        </div>
        <div
          v-if="quando !== 'todas'"
          class="flex flex-wrap items-center gap-2"
          data-etiquetas
        >
          <button
            v-for="titulo in escolhidas"
            :key="titulo"
            type="button"
            class="inline-flex items-center gap-1 px-3 text-sm rounded-full min-h-11 bg-n-slate-3 text-n-slate-12 hover:bg-n-slate-4 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            :aria-label="t(`${NS}.TIRAR_ETIQUETA`, { etiqueta: titulo })"
            @click="tirarEtiqueta(titulo)"
          >
            {{ titulo }}
            <span class="i-lucide-x size-3.5" aria-hidden="true" />
          </button>
          <div v-if="opcoesDeEtiqueta.length" class="w-48">
            <ChoiceSelect
              :model-value="null"
              :options="opcoesDeEtiqueta"
              :placeholder="t(`${NS}.ADICIONAR_ETIQUETA`)"
              :aria-label="t(`${NS}.ADICIONAR_ETIQUETA`)"
              @update:model-value="adicionarEtiqueta"
            />
          </div>
          <p
            v-if="!escolhidas.length"
            class="w-full m-0 text-sm text-n-amber-11"
            data-sem-etiqueta
          >
            {{ t(`${NS}.SEM_ETIQUETA`) }}
          </p>
        </div>
      </div>
      <p
        v-if="doModelo && ligada"
        class="m-0 text-sm text-n-slate-11"
        data-vai-para-a-meta
      >
        {{ t(`${NS}.VAI_PARA_A_META`) }}
      </p>
    </template>

    <template #depois>
      <div
        v-if="avisoDoModelo"
        class="flex items-start gap-3 p-4 rounded-xl"
        :class="
          avisoDoModelo === SITUACAO_DO_MODELO.RECUSADO
            ? 'bg-n-amber-2 ring-1 ring-inset ring-n-amber-6'
            : 'bg-n-blue-2 ring-1 ring-inset ring-n-blue-6'
        "
        role="status"
        :data-aviso-do-modelo="avisoDoModelo"
      >
        <span
          class="grid shrink-0 rounded-lg size-8 place-items-center bg-n-solid-1"
          :class="
            avisoDoModelo === SITUACAO_DO_MODELO.RECUSADO
              ? 'text-n-amber-11'
              : 'text-n-blue-11'
          "
          aria-hidden="true"
        >
          <span class="i-lucide-info size-4" />
        </span>
        <div class="flex flex-col gap-0.5 min-w-0">
          <p class="m-0 text-base font-semibold text-n-slate-12">
            {{ t(`${NS}.META.TITULO`) }}
          </p>
          <p class="m-0 text-sm text-n-slate-11">
            <!-- eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys -->
            {{ t(`${NS}.META.${avisoDoModelo}`) }}
          </p>
          <button
            v-if="avisoDoModelo === 'SEM_LEITURA'"
            type="button"
            data-ler-de-novo
            class="inline-flex items-center self-start px-1 text-sm font-semibold underline rounded-md min-h-11 underline-offset-4 text-n-blue-11 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            @click="lerModelo"
          >
            {{ t(`${NS}.META.LER_DE_NOVO`) }}
          </button>
        </div>
      </div>
    </template>
  </MensagemAutomatica>
</template>
