<script setup>
// #3669 (régua nova) — "Horário da equipe": abre com a resposta ("Seg a Sáb, 9h às 18h · Domingo fechado") e os
// atalhos (Comercial, Todos os dias, 24 horas), que salvam na hora com "Salvo · Desfazer". O quarto, Personalizar, é
// a porta de "Ajustar por dia": abre ali embaixo, recolhido até então, cada dia (DiaDoHorario, horas no ChoiceSelect)
// e o botão de salvar. "24 horas" é o canal sem horário (working_hours_enabled desligado): os dias ficam guardados.
// #3850: o cartão abre só com a resposta e um botão, "Mudar o horário". Os atalhos, os dias e o "Mudar na conta" do
// fuso ficam atrás dele: a primeira tela da parte tem um controle aqui, não cinco. Escolher um atalho que grava fecha
// o editor (a resposta nova aparece em cima, com "Salvo · Desfazer"); o horário personalizado abre já com os dias.
// Fechar o editor é "Pronto" e, com dias mudados e não salvos, "Descartar mudanças" (com "Desfazer"): nada fica
// pendente escondido, nem o erro de um pedido de que a pessoa desistiu.
import {
  computed,
  nextTick,
  onMounted,
  onUnmounted,
  ref,
  useId,
  watch,
} from 'vue';
import { onBeforeRouteLeave, onBeforeRouteUpdate } from 'vue-router';
import { useI18n } from 'vue-i18n';
import NextButton from 'dashboard/components-next/button/Button.vue';
import DiaDoHorario from '../../components/DiaDoHorario.vue';
import {
  diaValido,
  diasDaCaixa,
  paraWorkingHours,
} from '../../components/horarioDoCanal';
import SalvoDesfazer from './SalvoDesfazer.vue';
import ErroAoSalvar from './ErroAoSalvar.vue';
import DialogoDaCasa from 'dashboard/routes/dashboard/settings/funcoesDaEquipe/guiada/DialogoDaCasa.vue';
import {
  ATALHO,
  atalhoDoHorario,
  copiarHorario,
  diaModelo,
  diasDoAtalho,
  diasParaCopiar,
  gruposDoHorario,
  horaCurta,
} from './mensagensDoCanal';

const props = defineProps({
  caixa: { type: Object, required: true },
  podeMudar: { type: Boolean, default: false },
  fuso: { type: String, default: '' },
  podeMudarFuso: { type: Boolean, default: false },
  // Sem o horário único, quem só vê lê aqui o horário de sempre (#3790): o fuso é o do canal, não o da conta.
  fusoDoCanal: { type: Boolean, default: false },
  // { chave: 'SEMPRE' | 'NO_HORARIO' | 'FORA_DO_HORARIO', nome } ou null (sem agente de IA da plataforma).
  agente: { type: Object, default: null },
  // salvar(campos, { onde, desfazer, texto }) → Promise<boolean>
  salvar: { type: Function, required: true },
  salvo: { type: Object, default: null },
  erro: { type: Object, default: null },
  desfazendo: { type: Boolean, default: false },
});

const emit = defineEmits(['desfazer', 'tentar', 'largarErro']);

const { t } = useI18n();
const NS = 'HORARIO_DO_CANAL.PARTE.HORARIO';
const idDoTitulo = useId();
const idDosDias = useId();
const idDoEditor = useId();

const gravadosDias = computed(() => diasDaCaixa(props.caixa));
const gravados = computed(() =>
  JSON.stringify(paraWorkingHours(gravadosDias.value))
);
const dias = ref(diasDaCaixa(props.caixa));
const mudou = computed(
  () => JSON.stringify(paraWorkingHours(dias.value)) !== gravados.value
);
// O que veio do servidor (salvar, desfazer, outra aba) substitui os dias só quando a pessoa não estava no meio de uma
// mudança: o que ela mexeu e ainda não salvou continua na tela.
watch(gravados, (novo, antigo) => {
  if (JSON.stringify(paraWorkingHours(dias.value)) === antigo) {
    dias.value = diasDaCaixa(props.caixa);
  }
});

const ligado = computed(() => Boolean(props.caixa?.working_hours_enabled));

// A resposta do cartão, do que está gravado: "Seg a Sáb, 9h às 18h · Domingo fechado".
/* eslint-disable @intlify/vue-i18n/no-dynamic-keys */
const curto = n => t(`${NS}.DIA_CURTO.D${n}`);
const nomeDosDias = numeros => {
  if (numeros.length === 1) return t(`${NS}.DIA_LONGO.D${numeros[0]}`);
  if (numeros.length === 2) {
    return t(`${NS}.RESUMO.E`, { a: curto(numeros[0]), b: curto(numeros[1]) });
  }
  return t(`${NS}.RESUMO.ATE`, {
    de: curto(numeros[0]),
    ate: curto(numeros[numeros.length - 1]),
  });
};
/* eslint-enable @intlify/vue-i18n/no-dynamic-keys */
const horasDoGrupo = ({ jeito, modelo }) =>
  jeito === 'dia-todo'
    ? t(`${NS}.RESUMO.DIA_TODO`)
    : t(`${NS}.RESUMO.HORAS`, {
        abre: horaCurta(modelo.abre),
        fecha: horaCurta(modelo.fecha),
      });
// Uma lista de grupos: no computador, numa linha com "·"; no celular, um grupo por linha (o "·" some da vista, não do
// leitor de tela).
const resumoDe = (lista, comHorario) => {
  if (!comHorario) return [t(`${NS}.RESUMO.QUALQUER_HORA`)];
  const grupos = gruposDoHorario(lista);
  if (grupos.length === 1) {
    const [unico] = grupos;
    if (unico.jeito === 'fechado') return [t(`${NS}.RESUMO.NENHUM`)];
    if (unico.jeito === 'dia-todo') return [t(`${NS}.RESUMO.QUALQUER_HORA`)];
    return [t(`${NS}.RESUMO.TODOS`, { horas: horasDoGrupo(unico) })];
  }
  return grupos.map(grupo => {
    const nome = nomeDosDias(grupo.dias);
    if (grupo.jeito !== 'fechado') {
      return t(`${NS}.RESUMO.GRUPO`, {
        dias: nome,
        horas: horasDoGrupo(grupo),
      });
    }
    return grupo.dias.length === 1
      ? t(`${NS}.RESUMO.FECHADO`, { dias: nome })
      : t(`${NS}.RESUMO.FECHADOS`, { dias: nome });
  });
};
const resumo = computed(() => resumoDe(gravadosDias.value, ligado.value));
// O que os dias da tela, ainda não salvos, vão gravar: "Vai ficar: … Falta salvar."
const vaiFicar = computed(() =>
  resumoDe(dias.value, true).join(t(`${NS}.SEPARADOR`))
);

// Os atalhos: o marcado é o que descreve o horário gravado. A dica diz o que o toque grava, com as horas
// ("Seg a Sex, 9h às 18h"): as do primeiro dia aberto, como em diasDoAtalho.
const atual = computed(() => atalhoDoHorario(gravadosDias.value, ligado.value));
const horasDoAtalho = atalho => {
  const dia = diasDoAtalho(gravadosDias.value, atalho).find(d => d.ligado);
  return t(`${NS}.RESUMO.HORAS`, {
    abre: horaCurta(dia.abre),
    fecha: horaCurta(dia.fecha),
  });
};
const atalhos = computed(() => [
  {
    valor: ATALHO.COMERCIAL,
    rotulo: t(`${NS}.ATALHO.COMERCIAL`),
    dica: t(`${NS}.ATALHO.COMERCIAL_DICA`),
    horas: horasDoAtalho(ATALHO.COMERCIAL),
  },
  {
    valor: ATALHO.TODOS,
    rotulo: t(`${NS}.ATALHO.TODOS`),
    dica: t(`${NS}.ATALHO.TODOS_DICA`),
    horas: horasDoAtalho(ATALHO.TODOS),
  },
  {
    valor: ATALHO.H24,
    rotulo: t(`${NS}.ATALHO.H24`),
    dica: t(`${NS}.ATALHO.H24_DICA`),
  },
]);
const salvandoAtalho = ref(null);
const salvandoDias = ref(false);
// Um pedido de cada vez: atalho e dias não se atropelam (o último a chegar ganharia).
const ocupado = computed(() =>
  Boolean(salvandoAtalho.value || salvandoDias.value)
);
const naoSalvo = computed(() => props.podeMudar && mudou.value);

// "Ajustar por dia": recolhido; abre e fecha pelo Personalizar.
const aberto = ref(false);
// #3850: o editor (atalhos, dias e o link do fuso), atrás de "Mudar o horário".
const editando = ref(false);
const botaoMudar = ref(null);
const abrirEditor = () => {
  editando.value = true;
  // O horário de agora é personalizado: os dias dele já vêm abertos, que é onde ele se muda.
  if (atual.value === ATALHO.PERSONALIZAR) aberto.value = true;
};
// Gravou, "Pronto" ou "Descartar mudanças": o editor fecha, os dias voltam ao que está gravado (o que não foi salvo
// não fica escondido atrás do botão) e o foco volta ao botão (o atalho tocado some com o editor). O erro de um pedido
// de que a pessoa desistiu sai junto: o "Tentar de novo" dele gravaria o que ela acabou de largar.
const atalhoQueFalhou = ref(null);
const descartados = ref(null);
// O cartão aceso por 2 s quando a mensagem de fora do horário leva até ele (irAoCartao).
const destacado = ref(false);
let apagarDestaque = null;
// "Escolher um horário" da mensagem de fora do horário: depois de gravar, volta para ela (e o editor avisa isso).
const depoisDeGravar = ref(null);
const fecharEditor = async ({ descartar = false } = {}) => {
  editando.value = false;
  aberto.value = false;
  if (descartar) dias.value = diasDaCaixa(props.caixa);
  atalhoQueFalhou.value = null;
  emit('largarErro');
  await nextTick();
  botaoMudar.value?.focus();
};
// Depois de gravar, o editor só fecha quando a tela é o que foi gravado. Ela mexeu nos dias com o pedido no caminho, ou
// tinha dias não salvos num pedido que não os leva ("24 horas"), ou chegou um "Desfazer": o editor fica aberto, com o
// que ela montou e o "Vai ficar".
const mesmosDias = (a, b) =>
  JSON.stringify(paraWorkingHours(a)) === JSON.stringify(paraWorkingHours(b));
const fecharDepoisDeGravar = async enviados => {
  await nextTick();
  const sobrou = enviados ? !mesmosDias(dias.value, enviados) : naoSalvo.value;
  if (sobrou) return;
  await fecharEditor();
  const depois = depoisDeGravar.value;
  depoisDeGravar.value = null;
  // Volta para a mensagem: o destaque do cartão apaga, para um anel só chamar o olhar.
  if (depois) {
    clearTimeout(apagarDestaque);
    destacado.value = false;
  }
  depois?.();
};
const blocoDosDias = ref(null);
const abrirDias = async () => {
  aberto.value = true;
  await nextTick();
  blocoDosDias.value?.scrollIntoView({ behavior: 'smooth', block: 'nearest' });
  blocoDosDias.value?.querySelector('input, button')?.focus({
    preventScroll: true,
  });
};

const alternarDias = () => {
  if (aberto.value) aberto.value = false;
  else abrirDias();
};

const alternarEditor = () => {
  if (!editando.value) {
    descartados.value = null;
    abrirEditor();
    return;
  }
  // Com um pedido no caminho, fechar espera: o erro dele (e o "Tentar de novo") não pode ficar órfão.
  if (ocupado.value) return;
  depoisDeGravar.value = null;
  if (naoSalvo.value) descartados.value = dias.value;
  fecharEditor({ descartar: true });
};
// O botão de abrir e fechar o editor: "Mudar o horário", "Pronto" ou, com dias não salvos, "Descartar mudanças".
const rotuloDoBotao = computed(() => {
  if (!editando.value) return t(`${NS}.MUDAR`);
  return naoSalvo.value ? t(`${NS}.DESCARTAR`) : t(`${NS}.PRONTO`);
});
const iconeDoBotao = computed(() => {
  if (!editando.value) return 'i-lucide-pencil';
  return naoSalvo.value ? 'i-lucide-undo-2' : 'i-lucide-check';
});
const classeDoBotao = computed(() =>
  editando.value && naoSalvo.value
    ? 'bg-n-solid-1 text-n-slate-12 ring-n-slate-7 hover:bg-n-alpha-2'
    : 'bg-n-solid-1 text-n-blue-11 ring-n-blue-7 hover:bg-n-blue-2'
);
// "Desfazer" do descarte: o editor reabre com os dias que a pessoa tinha montado.
const voltarDescartados = async () => {
  const lista = descartados.value;
  descartados.value = null;
  editando.value = true;
  await nextTick();
  dias.value = lista;
  abrirDias();
};

// Comercial e Todos os dias trocam os dias da grade: com dias mudados e não salvos, pergunta antes ("24 horas" não
// mexe nos dias, então não pergunta).
const confirmarAtalho = ref(null);
// Três grupos ou mais não cabem numa linha boa: um por linha também no computador.
const umPorLinha = computed(() => resumo.value.length > 2);
const classeDoPonto = computed(() =>
  umPorLinha.value ? 'sr-only' : 'max-md:sr-only'
);
const classeDoGrupo = computed(() =>
  umPorLinha.value ? 'block' : 'block md:inline'
);
const atalhoPendente = ref(null);
const nomeDoPendente = computed(
  () => atalhos.value.find(a => a.valor === atalhoPendente.value)?.rotulo || ''
);
const escolher = async (atalho, { confirmado = false } = {}) => {
  // "24 horas" com o horário ligado (os 7 dias o dia todo) ainda grava o canal sem horário.
  const jaVale =
    atalho === atual.value && !(atalho === ATALHO.H24 && ligado.value);
  if (jaVale || ocupado.value) return;
  if (!confirmado && atalho !== ATALHO.H24 && naoSalvo.value) {
    atalhoPendente.value = atalho;
    confirmarAtalho.value?.abrir();
    return;
  }
  salvandoAtalho.value = atalho;
  atalhoQueFalhou.value = null;
  let gravou;
  let enviados = null;
  if (atalho === ATALHO.H24) {
    gravou = await props.salvar(
      { working_hours_enabled: false },
      {
        onde: 'horario',
        desfazer: { working_hours_enabled: true },
        texto: 'DESLIGOU_HORARIO',
      }
    );
  } else {
    const novos = diasDoAtalho(gravadosDias.value, atalho);
    enviados = novos;
    gravou = await props.salvar(
      {
        working_hours_enabled: true,
        working_hours: paraWorkingHours(novos),
      },
      {
        onde: 'horario',
        desfazer: {
          working_hours_enabled: ligado.value,
          working_hours: JSON.parse(gravados.value),
        },
        texto: atalho === ATALHO.TODOS ? 'ATALHO_TODOS' : 'ATALHO_COMERCIAL',
        // Gravou (agora ou no "Tentar de novo"): os dias da grade passam a ser os do atalho. Não gravou: a grade fica
        // como estava.
        aoSalvar: () => {
          dias.value = novos;
        },
      }
    );
  }
  salvandoAtalho.value = null;
  if (gravou) fecharDepoisDeGravar(enviados);
  else atalhoQueFalhou.value = atalho;
};

// Na tela, a semana começa na segunda, como a pessoa pensa o horário (esboço 03); o servidor guarda do domingo.
const diasNaTela = computed(() =>
  dias.value
    .map((dia, indice) => ({ dia, indice }))
    .sort((a, b) => ((a.dia.dia + 6) % 7) - ((b.dia.dia + 6) % 7))
);
const temErro = computed(() => dias.value.some(dia => !diaValido(dia)));
const nenhumDia = computed(() => !dias.value.some(dia => dia.ligado));

const modelo = computed(() => diaModelo(dias.value));
const podeCopiar = computed(() => diasParaCopiar(dias.value).length > 0);
const nomeDoModelo = computed(() =>
  modelo.value
    ? // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
      t(`${NS}.DIA_MODELO.D${modelo.value.dia}`)
    : ''
);

const mudarDia = (indice, dia) => {
  dias.value = dias.value.map((item, i) => (i === indice ? dia : item));
};

// Salvar os dias também liga o horário: com "24 horas" escolhido, é "Usar este horário".
const salvarDias = async () => {
  if (temErro.value || nenhumDia.value || ocupado.value) return;
  salvandoDias.value = true;
  const enviados = dias.value;
  const gravou = await props.salvar(
    {
      working_hours_enabled: true,
      working_hours: paraWorkingHours(enviados),
    },
    {
      onde: 'dias',
      desfazer: {
        working_hours_enabled: ligado.value,
        working_hours: JSON.parse(gravados.value),
      },
      texto: ligado.value ? 'SALVOU_DIAS' : 'LIGOU_HORARIO',
      tipo: 'texto',
    }
  );
  salvandoDias.value = false;
  if (gravou) fecharDepoisDeGravar(enviados);
};

const fraseDoAgente = computed(() =>
  props.agente
    ? // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
      t(`${NS}.AGENTE.${props.agente.chave}`, { nome: props.agente.nome })
    : ''
);
const frase = computed(() =>
  [fraseDoAgente.value, ligado.value ? t(`${NS}.VALE_PARA`) : '']
    .filter(Boolean)
    .join(' ')
);

const usarAtalhoPendente = () => {
  const atalho = atalhoPendente.value;
  atalhoPendente.value = null;
  if (atalho) escolher(atalho, { confirmado: true });
};
// No celular, com algo mudado (ou com os dias abertos em "24 horas", onde o botão é "Usar este horário"), o botão
// fica preso no pé da área que rola. `-bottom-8` desconta o `py-8` da área de
// Configurações, que senão deixa a barra 32 px acima da borda; abaixo dela fica a faixa do botão do menu
// (`max-md:pb-20` do layout). `z-30` passa por cima do visto dos dias (Checkbox, z-20) e fica abaixo do botão do menu
// (z-40).
const barraPresa = computed(
  () => naoSalvo.value || (props.podeMudar && aberto.value && !ligado.value)
);

// "Escolher um horário" (da mensagem de fora do horário): leva a pessoa ao cartão, com os atalhos à vista, e acende o
// cartão por 2 s para ela saber onde olhar.
const secao = ref(null);
const irAoCartao = ({ depois } = {}) => {
  depoisDeGravar.value = depois || null;
  descartados.value = null;
  abrirEditor();
  secao.value?.scrollIntoView({ behavior: 'smooth', block: 'start' });
  secao.value?.querySelector('h3')?.focus({ preventScroll: true });
  destacado.value = true;
  clearTimeout(apagarDestaque);
  apagarDestaque = setTimeout(() => {
    destacado.value = false;
  }, 2000);
};
defineExpose({ irAoCartao });

// Sair com dias mudados e não salvos pergunta antes (outra parte do canal ou outra tela); fechar a aba também.
const guarda = ref(null);
let responderGuarda = null;
const perguntarAntesDeSair = () => {
  if (!naoSalvo.value) return true;
  // Uma navegação nova com o diálogo aberto (o voltar do navegador) cancela a anterior: nenhuma fica pendurada.
  responderGuarda?.(false);
  guarda.value?.abrir();
  return new Promise(resolve => {
    responderGuarda = resolve;
  });
};
const responder = sair => {
  responderGuarda?.(sair);
  responderGuarda = null;
};
// "Ficar e salvar" cumpre o que diz: fica na tela, abre os dias e salva.
const ficarESalvar = () => {
  responder(false);
  editando.value = true;
  aberto.value = true;
  salvarDias();
};
onBeforeRouteLeave(perguntarAntesDeSair);
// Mesma parte do mesmo canal (só a consulta mudou) não pergunta; outra parte ou outro canal, sim.
onBeforeRouteUpdate((para, de) =>
  para.path === de.path ? true : perguntarAntesDeSair()
);
const avisarAoFechar = evento => {
  if (!naoSalvo.value) return;
  evento.preventDefault();
  evento.returnValue = '';
};
onMounted(() => window.addEventListener('beforeunload', avisarAoFechar));
onUnmounted(() => {
  window.removeEventListener('beforeunload', avisarAoFechar);
  responder(false);
  clearTimeout(apagarDestaque);
});

const meuSalvo = computed(() =>
  ['horario', 'dias'].includes(props.salvo?.onde) ? props.salvo : null
);
const meuErro = computed(() =>
  ['horario', 'dias'].includes(props.erro?.onde) ? props.erro : null
);
// Gravou no "Tentar de novo" do erro: fecha o editor como no caminho de primeira. Qualquer salvo novo tira o
// "Desfazer" do descarte.
watch(meuSalvo, salvo => {
  if (salvo) descartados.value = null;
  if (salvo && editando.value && !ocupado.value) fecharDepoisDeGravar();
});
const textoDoErro = computed(() => {
  const atalho = atalhos.value.find(a => a.valor === atalhoQueFalhou.value);
  return atalho ? t(`${NS}.ERRO_ATALHO`, { atalho: atalho.rotulo }) : '';
});

// O fuso só aparece quando ele muda a leitura das horas: a hora do canal é outra que a deste aparelho (pelo
// deslocamento, não pelo nome: Recife e São Paulo dão a mesma hora). O rótulo é o de Configurações da conta (#954,
// #1456), e o "Mudar na conta" vem com ele.
const deslocamento = fuso => {
  try {
    return new Intl.DateTimeFormat('en', {
      timeZone: fuso,
      timeZoneName: 'shortOffset',
    })
      .formatToParts(new Date())
      .find(parte => parte.type === 'timeZoneName')?.value;
  } catch {
    return null;
  }
};
const mostrarFuso = computed(() => {
  const doCanal = deslocamento(props.caixa?.timezone);
  return (
    Boolean(doCanal) &&
    doCanal !== deslocamento(Intl.DateTimeFormat().resolvedOptions().timeZone)
  );
});
</script>

<template>
  <section
    ref="secao"
    class="flex flex-col gap-6 p-6 transition-shadow shadow-sm md:p-8 rounded-2xl bg-n-solid-1 ring-inset scroll-mt-4"
    :class="
      destacado
        ? 'ring-2 ring-n-blue-8'
        : 'ring-1 ring-n-weak dark:ring-n-slate-6'
    "
    :aria-labelledby="idDoTitulo"
    data-cartao-do-horario
  >
    <header class="flex flex-col gap-4 md:flex-row md:items-start">
      <div class="flex items-start flex-1 min-w-0 gap-4">
        <span
          class="items-center justify-center hidden rounded-xl size-12 shrink-0 bg-n-blue-3 text-n-blue-11 md:flex"
          aria-hidden="true"
        >
          <span class="i-lucide-clock size-6" />
        </span>
        <div class="flex flex-col min-w-0 gap-1">
          <h3
            :id="idDoTitulo"
            tabindex="-1"
            class="m-0 text-sm font-semibold text-n-slate-11 focus:outline-none"
          >
            {{ $t(`${NS}.TITULO`) }}
          </h3>
          <p
            class="m-0 text-xl font-semibold leading-snug md:text-2xl text-n-slate-12 md:text-balance"
            aria-live="polite"
            data-resumo-do-horario
          >
            <template v-for="(grupo, i) in resumo" :key="i">
              <span v-if="i" :class="classeDoPonto">{{
                $t(`${NS}.SEPARADOR`)
              }}</span>
              <span :class="classeDoGrupo">{{ grupo }}</span>
            </template>
          </p>
          <p
            v-if="mostrarFuso"
            class="flex flex-wrap items-center m-0 text-sm gap-x-1.5 text-n-slate-11"
            data-fuso
          >
            <span class="inline-flex items-center gap-1.5">
              <span
                class="i-lucide-globe size-3.5 shrink-0"
                aria-hidden="true"
              />
              {{
                fusoDoCanal
                  ? $t(`${NS}.FUSO_DO_CANAL`, { fuso })
                  : fuso
                    ? $t(`${NS}.FUSO`, { fuso })
                    : $t(`${NS}.FUSO_SEM_NOME`)
              }}
            </span>
            <template v-if="podeMudarFuso && editando">
              <span class="max-md:hidden" aria-hidden="true">{{
                $t(`${NS}.SEPARADOR`)
              }}</span>
              <router-link
                data-mudar-fuso
                :to="{ name: 'general_settings_index' }"
                class="inline-flex items-center py-3 -my-3 font-semibold underline rounded-md underline-offset-4 text-n-blue-11 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
              >
                {{ $t(`${NS}.MUDAR_FUSO`) }}
              </router-link>
            </template>
          </p>
        </div>
      </div>
      <!-- #3850: um botão só na primeira tela; o resto do horário está atrás dele. -->
      <div
        v-if="podeMudar"
        class="flex flex-wrap items-center gap-x-3 gap-y-1 md:shrink-0"
      >
        <!-- No celular, com o editor aberto, fechar fica no fim dele (depois de escolher), não antes da pergunta. -->
        <button
          ref="botaoMudar"
          type="button"
          data-mudar-horario
          :aria-expanded="editando"
          :aria-controls="idDoEditor"
          class="inline-flex items-center justify-center gap-2 px-5 text-sm font-semibold transition min-h-11 rounded-xl ring-1 ring-inset disabled:opacity-60 disabled:cursor-wait focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
          :class="[classeDoBotao, { 'max-md:hidden': editando }]"
          :disabled="editando && ocupado"
          :data-descartar="(editando && naoSalvo) || undefined"
          @click="alternarEditor"
        >
          <span class="size-4" :class="iconeDoBotao" aria-hidden="true" />
          {{ rotuloDoBotao }}
        </button>
      </div>
    </header>

    <SalvoDesfazer
      v-if="descartados"
      :texto="$t(`${NS}.DESCARTOU`)"
      data-descartou
      @desfazer="voltarDescartados"
    />
    <ErroAoSalvar
      v-else-if="meuErro?.onde === 'horario'"
      :caixa="caixa"
      tipo="chave"
      :texto="textoDoErro"
      :tentando="meuErro.tentando"
      @tentar="emit('tentar')"
    />
    <SalvoDesfazer
      v-else-if="meuSalvo?.onde === 'horario'"
      :texto="$t(`HORARIO_DO_CANAL.PARTE.SALVO.${meuSalvo.texto}`)"
      :desfazendo="desfazendo"
      :pode-desfazer="Boolean(meuSalvo.desfazer)"
      @desfazer="emit('desfazer')"
    />

    <!-- #3850: o editor, atrás de "Mudar o horário". v-show, para o que a pessoa mexeu nos dias continuar ali. -->
    <div
      v-show="editando"
      :id="idDoEditor"
      class="flex flex-col gap-6"
      data-editor-do-horario
    >
      <div v-if="podeMudar" class="flex flex-col gap-0.5 -mb-2">
        <p class="m-0 text-base font-semibold text-n-slate-12">
          {{ $t(`${NS}.PERGUNTA`) }}
        </p>
        <p class="m-0 text-sm text-n-slate-11" data-dica-do-editor>
          {{
            depoisDeGravar
              ? $t(`${NS}.VOLTA_PARA_FORA`)
              : $t(`${NS}.TOCAR_SALVA`)
          }}
        </p>
      </div>
      <!-- Quem só vê lê o resumo acima: os atalhos são escolhas, e travados só ocupariam a vez da resposta (#3790). -->
      <div
        v-if="podeMudar"
        role="group"
        :aria-label="$t(`${NS}.ATALHO.ROTULO`)"
        class="grid grid-cols-2 gap-3 lg:grid-cols-4"
        data-atalhos
      >
        <button
          v-for="atalho in atalhos"
          :key="atalho.valor"
          type="button"
          :data-atalho="atalho.valor"
          :aria-pressed="atual === atalho.valor"
          :aria-busy="salvandoAtalho === atalho.valor"
          :disabled="!podeMudar || ocupado"
          class="relative flex flex-col items-start gap-0.5 px-4 py-3 text-left transition-colors rounded-xl min-h-16 ring-inset focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11 disabled:cursor-default"
          :class="
            atual === atalho.valor
              ? 'ring-2 ring-n-blue-8 bg-n-blue-2 dark:bg-n-blue-3'
              : 'ring-1 ring-n-weak dark:ring-n-slate-6 enabled:hover:bg-n-slate-2 dark:enabled:hover:bg-n-alpha-2'
          "
          @click="escolher(atalho.valor)"
        >
          <span
            class="flex items-center gap-1.5 text-sm font-semibold"
            :class="
              atual === atalho.valor ? 'text-n-blue-11' : 'text-n-slate-12'
            "
          >
            {{ atalho.rotulo }}
            <span
              v-if="salvandoAtalho === atalho.valor"
              class="i-lucide-loader-circle size-4 animate-spin"
              aria-hidden="true"
            />
            <span
              v-else-if="atual === atalho.valor"
              class="i-lucide-check size-4"
              aria-hidden="true"
            />
          </span>
          <span class="text-sm text-n-slate-11">
            {{ atalho.dica }}
            <span v-if="atalho.horas" class="block">{{ atalho.horas }}</span>
          </span>
        </button>
        <!-- Personalizar: não grava nada, abre os dias ("Ajustar por dia"). Marcado quando o horário gravado é outro. -->
        <button
          type="button"
          :data-atalho="ATALHO.PERSONALIZAR"
          data-ajustar-por-dia
          :aria-expanded="aberto"
          :aria-controls="idDosDias"
          :disabled="!podeMudar && !aberto && atual !== ATALHO.PERSONALIZAR"
          class="relative flex flex-col items-start gap-0.5 px-4 py-3 text-left transition-colors rounded-xl min-h-16 ring-inset focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11 disabled:cursor-default"
          :class="
            atual === ATALHO.PERSONALIZAR
              ? 'ring-2 ring-n-blue-8 bg-n-blue-2 dark:bg-n-blue-3'
              : aberto
                ? 'ring-1 ring-n-slate-8 enabled:hover:bg-n-slate-2 dark:enabled:hover:bg-n-alpha-2'
                : 'ring-1 ring-n-weak dark:ring-n-slate-6 enabled:hover:bg-n-slate-2 dark:enabled:hover:bg-n-alpha-2'
          "
          @click="alternarDias"
        >
          <span
            class="flex items-center w-full gap-1.5 text-sm font-semibold"
            :class="
              atual === ATALHO.PERSONALIZAR
                ? 'text-n-blue-11'
                : 'text-n-slate-12'
            "
          >
            {{ $t(`${NS}.ATALHO.PERSONALIZAR`) }}
            <template v-if="atual === ATALHO.PERSONALIZAR">
              <span class="i-lucide-check size-4" aria-hidden="true" />
              <span class="sr-only">{{ $t(`${NS}.ATALHO.ATUAL`) }}</span>
            </template>
            <span
              class="ms-auto transition-transform i-lucide-chevron-down size-4"
              :class="aberto ? 'rotate-180' : ''"
              aria-hidden="true"
            />
          </span>
          <span class="text-sm text-n-slate-11">
            {{ $t(`${NS}.AJUSTAR`) }}
            <span
              v-if="!aberto && naoSalvo"
              class="text-n-amber-11"
              data-falta-salvar-fechado
            >
              {{ $t(`${NS}.FALTA_SALVAR_CURTO`) }}
            </span>
          </span>
        </button>
      </div>

      <div v-show="aberto" class="flex flex-col gap-4">
        <div
          :id="idDosDias"
          ref="blocoDosDias"
          class="flex flex-col gap-4"
          data-bloco-dos-dias
        >
          <p v-if="!ligado" class="m-0 text-sm text-n-slate-11" data-se-ligar>
            {{ $t(`${NS}.SE_LIGAR`) }}
          </p>
          <div
            class="flex flex-col divide-y divide-n-weak rounded-xl ring-1 ring-inset ring-n-weak dark:ring-n-slate-6 md:max-w-2xl"
            data-dias
          >
            <DiaDoHorario
              v-for="{ dia, indice } in diasNaTela"
              :key="dia.dia"
              :model-value="dia"
              :mostrar-total="false"
              :desabilitado="!podeMudar || ocupado"
              @update:model-value="mudarDia(indice, $event)"
            />
          </div>
          <p
            v-if="nenhumDia"
            class="m-0 text-sm text-n-amber-11"
            role="status"
            data-nenhum-dia
          >
            {{ $t(`${NS}.NENHUM_DIA`) }}
          </p>
          <div
            v-if="podeMudar"
            class="flex flex-wrap items-center gap-x-4 gap-y-2"
            :class="
              barraPresa
                ? 'max-md:sticky max-md:-bottom-8 max-md:z-30 max-md:-mx-6 max-md:px-6 max-md:py-3 max-md:border-t max-md:border-n-weak max-md:bg-n-solid-1'
                : ''
            "
            data-barra-de-salvar
          >
            <NextButton
              data-salvar-dias
              :label="ligado ? $t(`${NS}.SALVAR`) : $t(`${NS}.LIGAR_COM_ESTE`)"
              :is-loading="salvandoDias"
              :disabled="
                temErro ||
                nenhumDia ||
                (ligado && !mudou) ||
                Boolean(salvandoAtalho)
              "
              class="min-h-11"
              @click="salvarDias"
            />
            <button
              v-if="podeCopiar"
              type="button"
              data-copiar
              :class="barraPresa ? 'max-md:hidden' : ''"
              class="inline-flex items-center px-1 text-sm font-semibold underline rounded-md min-h-11 underline-offset-4 text-n-blue-11 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
              @click="dias = copiarHorario(dias)"
            >
              {{ $t(`${NS}.COPIAR`, { dia: nomeDoModelo }) }}
            </button>
            <span
              v-if="barraPresa && !temErro && !nenhumDia"
              class="text-sm text-n-slate-11"
              data-falta-salvar
            >
              {{
                ligado
                  ? $t(`${NS}.VAI_FICAR`, { resumo: vaiFicar })
                  : $t(`${NS}.FALTA_LIGAR`)
              }}
            </span>
          </div>
        </div>
      </div>
      <button
        v-if="podeMudar"
        type="button"
        data-fechar-editor
        :aria-expanded="editando"
        :aria-controls="idDoEditor"
        :disabled="ocupado"
        class="inline-flex items-center justify-center w-full gap-2 px-5 text-sm font-semibold transition md:hidden min-h-11 rounded-xl ring-1 ring-inset disabled:opacity-60 disabled:cursor-wait focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
        :class="classeDoBotao"
        @click="alternarEditor"
      >
        <span class="size-4" :class="iconeDoBotao" aria-hidden="true" />
        {{ rotuloDoBotao }}
      </button>
    </div>

    <!-- Fora do bloco que recolhe: fechar os dias não esconde o erro (nem o "Tentar de novo") do salvar. -->
    <ErroAoSalvar
      v-if="meuErro?.onde === 'dias'"
      :caixa="caixa"
      :tentando="meuErro.tentando"
      @tentar="emit('tentar')"
    />
    <SalvoDesfazer
      v-else-if="meuSalvo?.onde === 'dias'"
      :texto="$t(`HORARIO_DO_CANAL.PARTE.SALVO.${meuSalvo.texto}`)"
      :desfazendo="desfazendo"
      :pode-desfazer="Boolean(meuSalvo.desfazer)"
      @desfazer="emit('desfazer')"
    />

    <p
      v-if="frase"
      class="flex items-start gap-2 m-0 text-sm text-n-slate-11"
      data-frase-do-horario
    >
      <span
        :class="agente ? 'i-lucide-sparkles' : 'i-lucide-info'"
        class="size-4 mt-0.5 shrink-0"
        aria-hidden="true"
      />
      {{ frase }}
    </p>

    <DialogoDaCasa
      ref="guarda"
      tipo="destrutivo"
      icone="i-lucide-clock"
      :titulo="$t(`${NS}.SAIR.TITULO`)"
      :texto="$t(`${NS}.SAIR.TEXTO`)"
      :seguro="$t(`${NS}.SAIR.FICAR`)"
      :acao="$t(`${NS}.SAIR.SAIR`)"
      seguro-principal
      @seguro="ficarESalvar"
      @acao="responder(true)"
    />
    <DialogoDaCasa
      ref="confirmarAtalho"
      tipo="destrutivo"
      icone="i-lucide-clock"
      :titulo="$t(`${NS}.TROCAR.TITULO`)"
      :texto="$t(`${NS}.TROCAR.TEXTO`, { atalho: nomeDoPendente })"
      :seguro="$t(`${NS}.TROCAR.FICAR`)"
      :acao="$t(`${NS}.TROCAR.USAR`, { atalho: nomeDoPendente })"
      seguro-principal
      @seguro="atalhoPendente = null"
      @acao="usarAtalhoPendente"
    />
  </section>
</template>
