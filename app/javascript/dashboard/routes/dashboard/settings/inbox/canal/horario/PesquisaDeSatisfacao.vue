<script setup>
// #3669 (esboços 03 e 19) — a pesquisa de satisfação (o CSAT de sempre) como uma mensagem automática: a chave salva na
// hora, o balão mostra o que o cliente vê no canal dele (carinhas ou estrelas no chat do site, o botão do modelo no
// WhatsApp oficial, o link nos outros) e "Editar a mensagem" abre o texto, o jeito de responder e em quais conversas
// perguntar. Os padrões vão em português, nunca os do Chatwoot em inglês.
// WhatsApp oficial e WhatsApp da Twilio: a pergunta é um modelo que a Meta aprova antes. Ligar sem modelo (ou com o
// recusado) manda o modelo primeiro; mudar o texto manda de novo. O aviso embaixo diz em que pé a Meta está.
import { computed, onMounted, onUnmounted, ref, useId, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { CSAT_DISPLAY_TYPES } from 'shared/constants/messages';
import ChoiceSelect from 'dashboard/components-next/choice-select/ChoiceSelect.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import MensagemAutomatica from './MensagemAutomatica.vue';
import AvisoDoModelo from './AvisoDoModelo.vue';
import {
  JEITO_DA_PESQUISA,
  SITUACAO_DO_MODELO,
  jeitoDaPesquisa,
  motivoDaRecusa,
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
const motivo = computed(() => motivoDaRecusa(leitura.value));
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
// Na edição, à vista só o texto e em quais conversas perguntar; o jeito de responder e o texto do botão (raros) ficam
// em "Mais opções".
const maisOpcoes = ref(false);
const idMaisOpcoes = useId();
// Ligando pelo editor (WhatsApp oficial sem modelo aprovado): salvar a pergunta é o que liga.
const ligando = ref(false);
// Ligou (inclusive pelo "Tentar de novo" do aviso, que não passa pelo editor): o editor volta a ser o de sempre, e salvar
// de novo não manda outro modelo à Meta.
watch(ligada, valor => {
  if (valor) ligando.value = false;
});
// Ao ligar, o aviso de erro não tem "Tentar de novo": tocar em "Ligar a pesquisa" de novo é o caminho. Com a mesma
// pergunta, reusa o modelo que a Meta já recebeu na tentativa que falhou, em vez de mandar outro.
let modeloDoLigar = null;
watch(ligando, valor => {
  if (!valor) modeloDoLigar = null;
});
const aoEditar = valor => {
  editando.value = valor;
  if (!valor) {
    ligando.value = false;
    return;
  }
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

const mensagem = ref(null);

// Em quais conversas pergunta, como está gravado (aparece também para quem só vê). Sem etiqueta é em todas, e a
// descrição já diz isso: o resumo só aparece com etiqueta.
const resumoDoQuando = computed(() => {
  const regras = config.value.survey_rules || {};
  const valores = regras.values || [];
  // Desligada, o resumo diz o que vale quando ligar.
  const grupo = ligada.value ? 'RESUMO' : 'RESUMO_DESLIGADA';
  if (!valores.length) return '';
  const lista = valores.join(', ');
  return regras.operator === 'does_not_contain'
    ? // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
      t(`${NS}.${grupo}.SEM`, { etiquetas: lista })
    : // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
      t(`${NS}.${grupo}.COM`, { etiquetas: lista });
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

// O balão da prévia mostra a escala como o cliente vê (estrelas ou carinhas): símbolos, não texto para traduzir.
const ESTRELA = '★';
const CARINHAS = ['😞', '😕', '😐', '🙂', '😍'];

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
  // No oficial sem modelo (ou com o recusado), a pergunta vai para a Meta: antes de mandar, a pessoa a vê e pode
  // escrever a dela. Salvar o editor manda e liga; cancelar deixa tudo como estava.
  if (novo && !ligada.value && precisaDeModeloNovo.value) {
    if (ligando.value) return;
    ligando.value = true;
    mensagem.value?.abrir();
    return;
  }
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
    tipo: 'texto',
  };
  if (ligando.value) {
    const base = configCompleta(mudancas);
    const chave = JSON.stringify(base);
    if (modeloDoLigar?.chave !== chave) {
      modeloDoLigar = { chave, modelo: modeloUmaVez(base) };
    }
    const { modelo } = modeloDoLigar;
    const deu = await props.salvar(null, {
      ...opcoes,
      desfazer: { csat_survey_enabled: false },
      texto: 'LIGOU_PESQUISA',
      tipo: 'ligar',
      antes: async () => ({
        csat_survey_enabled: true,
        csat_config: { ...base, template: await modelo() },
      }),
    });
    lerModelo();
    return deu;
  }
  // Compara com o que vale hoje (o padrão quando não há texto gravado). Desligada também manda: o modelo é o que vai
  // quando ligar.
  const mudouOModelo =
    doModelo.value &&
    (situacao.value === SITUACAO_DO_MODELO.RECUSADO ||
      texto !== (config.value.message || padrao.value) ||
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

// #3770 — recusada: a pergunta pronta (a padrão) vai para a Meta num toque, sem escrever nada. Não aparece quando a
// recusada já é ela. Leva o que está gravado (botão, regras); só a pergunta muda.
const sugerida = computed(() =>
  (config.value.message || padrao.value) === padrao.value ? '' : padrao.value
);
const enviandoSugerida = ref(false);
const usarSugerida = async () => {
  if (enviandoSugerida.value) return;
  enviandoSugerida.value = true;
  const base = configCompleta({ message: padrao.value });
  const modelo = modeloUmaVez(base);
  await props.salvar(null, {
    onde: 'pesquisa',
    desfazer: null,
    texto: 'ENVIOU_PERGUNTA_PRONTA',
    antes: async () => ({
      csat_config: { ...base, template: await modelo() },
    }),
  });
  enviandoSugerida.value = false;
  lerModelo();
};

const avisoDoModelo = computed(() => {
  if (!doModelo.value) return null;
  if (leitura.value?.erro) return 'SEM_LEITURA';
  if (!situacao.value) return 'LENDO';
  return situacao.value;
});
// A linha diz o estado quando a pesquisa não está indo: esperando a Meta ou parada pela recusa.
const descricao = computed(() => {
  if (ligada.value && avisoDoModelo.value === SITUACAO_DO_MODELO.RECUSADO) {
    return t(`${NS}.PARADA`);
  }
  if (ligada.value && avisoDoModelo.value === SITUACAO_DO_MODELO.EM_ANALISE) {
    return t(`${NS}.ESPERANDO`);
  }
  return t(`${NS}.QUANDO_VAI`);
});
const avisoEmCima = computed(() =>
  [SITUACAO_DO_MODELO.EM_ANALISE, SITUACAO_DO_MODELO.RECUSADO].includes(
    avisoDoModelo.value
  )
);

// Em análise, a tela confere sozinha a cada minuto (só com a aba à vista): a pessoa vê quando a Meta aprovar.
let relogio = null;
const parar = () => {
  clearInterval(relogio);
  relogio = null;
};
watch(
  () => situacao.value === SITUACAO_DO_MODELO.EM_ANALISE,
  emAnalise => {
    parar();
    if (!emAnalise) return;
    relogio = setInterval(() => {
      if (document.visibilityState === 'visible') lerModelo();
    }, 60000);
  },
  { immediate: true }
);
onUnmounted(parar);
</script>

<template>
  <MensagemAutomatica
    ref="mensagem"
    data-pesquisa
    :titulo="t(`${NS}.TITULO`)"
    icone="i-lucide-smile"
    :descricao="descricao"
    :ligada="ligada"
    :texto="config.message || ''"
    :padrao="padrao"
    :pode-mudar="podeMudar"
    :chave-travada="doModelo && avisoDoModelo === 'LENDO'"
    :salvando-chave="salvandoChave"
    :maximo="200"
    :salvar-texto="salvarTexto"
    :sem-editar="avisoDoModelo === SITUACAO_DO_MODELO.RECUSADO"
    :rotulo-salvar="ligando ? t(`${NS}.LIGAR`) : t(`${NS}.SALVAR`)"
    @alternar="alternar"
    @editando="aoEditar"
  >
    <template #aviso>
      <p
        v-if="ligada && resumoDoQuando && !editando"
        class="m-0 text-sm text-n-slate-11"
        data-resumo-do-quando
      >
        {{ resumoDoQuando }}
      </p>
      <AvisoDoModelo
        v-if="ligada && avisoEmCima"
        :aviso-do-modelo="avisoDoModelo"
        :pode-trocar="podeMudar"
        :editando="editando"
        :motivo="motivo"
        :sugerida="sugerida"
        :enviando="enviandoSugerida"
        @usar-sugerida="usarSugerida"
        @ler-de-novo="lerModelo"
        @trocar="mensagem?.abrir()"
      />
      <slot name="aviso" :ligando="ligando" />
    </template>

    <template #balao>
      <p
        v-if="jeito === JEITO_DA_PESQUISA.SITE"
        class="flex gap-2 m-0 text-xl"
        aria-hidden="true"
        data-carinhas
      >
        <template v-if="noBalao.jeito === CSAT_DISPLAY_TYPES.STAR">
          <span v-for="n in 5" :key="n" class="text-n-amber-9">{{
            ESTRELA
          }}</span>
        </template>
        <template v-else>
          <span v-for="carinha in CARINHAS" :key="carinha">{{ carinha }}</span>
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
      <button
        v-if="jeito === JEITO_DA_PESQUISA.SITE || doModelo"
        type="button"
        data-mais-opcoes
        :aria-expanded="maisOpcoes"
        :aria-controls="idMaisOpcoes"
        class="inline-flex items-center self-start gap-1.5 -mx-1 px-1 text-sm font-semibold rounded-md min-h-11 text-n-slate-12 hover:text-n-blue-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        @click="maisOpcoes = !maisOpcoes"
      >
        <span
          class="transition-transform i-lucide-chevron-right size-4"
          :class="maisOpcoes ? 'rotate-90' : ''"
          aria-hidden="true"
        />
        {{ t(`${NS}.MAIS_OPCOES`) }}
      </button>
      <div
        v-if="jeito === JEITO_DA_PESQUISA.SITE"
        v-show="maisOpcoes"
        :id="idMaisOpcoes"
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
        v-show="maisOpcoes"
        :id="idMaisOpcoes"
        v-model="textoDoBotao"
        data-texto-do-botao
        :label="t(`${NS}.BOTAO`)"
        :max-length="25"
      />
      <p
        v-if="doModelo && (ligada || ligando)"
        class="m-0 text-sm text-n-slate-11"
        data-vai-para-a-meta
      >
        {{
          ligando
            ? t(`${NS}.VAI_PARA_A_META_AO_LIGAR`)
            : t(`${NS}.VAI_PARA_A_META`)
        }}
      </p>
    </template>

    <template #depois>
      <AvisoDoModelo
        v-if="ligada && avisoDoModelo && !avisoEmCima"
        :aviso-do-modelo="avisoDoModelo"
        @ler-de-novo="lerModelo"
      />
    </template>
  </MensagemAutomatica>
</template>
