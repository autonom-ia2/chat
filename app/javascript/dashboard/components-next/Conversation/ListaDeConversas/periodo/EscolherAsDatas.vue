<script setup>
// #3901 — "Escolher as datas…" do filtro "Última mensagem": um mês por vez, toca no
// primeiro dia e depois no último (ao contrário também vale), dias futuros desligados, e o
// resumo mostra o resultado antes de aplicar. Um dia só vale como aquele dia. "Voltar"
// volta ao menu do Filtrar; Esc e tocar fora só fecham. A janela é o Dialog do design
// system (<dialog> modal: foco preso enquanto está aberta). Teclado como no seletor de
// data do WAI-ARIA: um dia no Tab, setas andam pelos dias, PageUp/PageDown trocam o mês.
import { computed, nextTick, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import {
  diaDaMensagem,
  idiomaDoPainel,
} from 'dashboard/components-next/conversa-canal/dataDaConversa';
import {
  diaAntes,
  diaCurto,
  intervaloDoPeriodo,
  periodoPersonalizado,
} from 'dashboard/helper/periodoDaUltimaMensagem';

const props = defineProps({
  fuso: { type: String, default: undefined },
});
const emit = defineEmits(['aplicar', 'voltar']);
const { t, locale } = useI18n();

const janela = ref(null);
const mes = ref(''); // aaaa-mm
const primeiro = ref('');
const ultimo = ref('');
const hoje = ref('');
// O dia que fica no Tab (tabindex móvel).
const foco = ref('');
const grade = ref(null);

const idioma = computed(() => idiomaDoPainel(locale.value));
const doisDigitos = numero => String(numero).padStart(2, '0');
const mesDoDia = dia => dia.slice(0, 7);
const partesDoMes = chave => chave.split('-').map(Number);
const dataUtc = (ano, mesNumero, dia) =>
  new Date(Date.UTC(ano, mesNumero - 1, dia));

const abrir = async periodo => {
  hoje.value = diaDaMensagem(Math.floor(Date.now() / 1000), props.fuso);
  if (periodoPersonalizado(periodo)) {
    const { de, ate } = intervaloDoPeriodo(periodo);
    primeiro.value = de;
    ultimo.value = ate;
    mes.value = mesDoDia(ate);
  } else {
    primeiro.value = '';
    ultimo.value = '';
    mes.value = mesDoDia(hoje.value);
  }
  foco.value = ultimo.value || hoje.value;
  janela.value?.open();
  // Quem abriu pelo teclado já está no dia escolhido, e as setas andam dali.
  await nextTick();
  grade.value?.querySelector(`[data-dia="${foco.value}"]`)?.focus();
};

const formatar = (opcoes, data) =>
  new Intl.DateTimeFormat(idioma.value, { timeZone: 'UTC', ...opcoes }).format(
    data
  );

const nomeDoMes = computed(() => {
  if (!mes.value) return '';
  const [ano, mesNumero] = partesDoMes(mes.value);
  const nome = formatar(
    { month: 'long', year: 'numeric' },
    dataUtc(ano, mesNumero, 1)
  );
  return nome.charAt(0).toLocaleUpperCase(idioma.value) + nome.slice(1);
});

// 7 de junho de 2026 é domingo: a semana começa no domingo, como no calendário do celular.
const semana = computed(() =>
  Array.from({ length: 7 }, (_, indice) => ({
    curta: formatar({ weekday: 'narrow' }, dataUtc(2026, 6, 7 + indice)),
    longa: formatar({ weekday: 'long' }, dataUtc(2026, 6, 7 + indice)),
  }))
);

const fim = computed(() => {
  if (!primeiro.value) return null;
  const outro = ultimo.value || primeiro.value;
  return intervaloDoPeriodo({ de: primeiro.value, ate: outro });
});

const dias = computed(() => {
  if (!mes.value) return [];
  const [ano, mesNumero] = partesDoMes(mes.value);
  const vazios = dataUtc(ano, mesNumero, 1).getUTCDay();
  const total = dataUtc(ano, mesNumero + 1, 0).getUTCDate();
  const lista = Array.from({ length: vazios }, (_, indice) => ({
    chave: `vazio-${indice}`,
    vazio: true,
  }));
  for (let numero = 1; numero <= total; numero += 1) {
    const dia = `${mes.value}-${doisDigitos(numero)}`;
    const ponta =
      Boolean(fim.value) && (dia === fim.value.de || dia === fim.value.ate);
    const coluna = (vazios + numero - 1) % 7;
    lista.push({
      chave: dia,
      dia,
      numero,
      // A faixa entre os dois dias arredonda no começo e no fim de cada semana.
      comecoDaLinha: coluna === 0 || numero === 1,
      fimDaLinha: coluna === 6 || numero === total,
      futuro: dia > hoje.value,
      hoje: dia === hoje.value,
      ponta,
      meio: Boolean(fim.value) && dia > fim.value.de && dia < fim.value.ate,
      nome: formatar(
        { day: 'numeric', month: 'long', year: 'numeric' },
        dataUtc(ano, mesNumero, numero)
      ),
    });
  }
  return lista;
});

const noUltimoMes = computed(() => mes.value >= mesDoDia(hoje.value));
const mudarMes = passo => {
  const [ano, mesNumero] = partesDoMes(mes.value);
  const data = dataUtc(ano, mesNumero + passo, 1);
  mes.value = `${data.getUTCFullYear()}-${doisDigitos(data.getUTCMonth() + 1)}`;
  // O dia no Tab passa para o mês novo (o dia 1, ou hoje no mês atual): sem isso, o Tab pularia a grade.
  const primeiroDoMes = `${mes.value}-01`;
  foco.value = primeiroDoMes > hoje.value ? hoje.value : primeiroDoMes;
};

const PASSO_DA_TECLA = {
  ArrowLeft: -1,
  ArrowRight: 1,
  ArrowUp: -7,
  ArrowDown: 7,
};
const destinoDaTecla = (tecla, dia) => {
  if (PASSO_DA_TECLA[tecla]) return diaAntes(dia, -PASSO_DA_TECLA[tecla]);
  const semanaDoDia = new Date(Date.parse(dia)).getUTCDay();
  if (tecla === 'Home') return diaAntes(dia, semanaDoDia);
  if (tecla === 'End') return diaAntes(dia, semanaDoDia - 6);
  if (tecla === 'PageUp' || tecla === 'PageDown') {
    const [ano, mesNumero, numero] = dia.split('-').map(Number);
    const passo = tecla === 'PageUp' ? -1 : 1;
    const ultimoDoMes = dataUtc(ano, mesNumero + passo + 1, 0).getUTCDate();
    const data = dataUtc(ano, mesNumero + passo, Math.min(numero, ultimoDoMes));
    return data.toISOString().slice(0, 10);
  }
  return null;
};
const teclar = async (evento, dia) => {
  const destino = destinoDaTecla(evento.key, dia);
  if (!destino) return;
  evento.preventDefault();
  // Dia futuro está desligado: as setas param em hoje.
  foco.value = destino > hoje.value ? hoje.value : destino;
  mes.value = mesDoDia(foco.value);
  await nextTick();
  grade.value?.querySelector(`[data-dia="${foco.value}"]`)?.focus();
};

const tocar = dia => {
  foco.value = dia;
  if (!primeiro.value || ultimo.value) {
    primeiro.value = dia;
    ultimo.value = '';
    return;
  }
  ultimo.value = dia;
};

const resumo = computed(() => {
  if (!fim.value) return '';
  const { de, ate } = fim.value;
  if (de === ate) {
    return t('LISTA_DE_CONVERSAS.PERIODO.RESUMO_UM_DIA', { dia: diaCurto(de) });
  }
  return ate === hoje.value
    ? t('LISTA_DE_CONVERSAS.PERIODO.RESUMO_ATE_HOJE', {
        de: diaCurto(de),
        ate: diaCurto(ate),
      })
    : t('LISTA_DE_CONVERSAS.PERIODO.RESUMO', {
        de: diaCurto(de),
        ate: diaCurto(ate),
      });
});

const aplicar = () => {
  if (!fim.value) return;
  emit('aplicar', { ...fim.value });
  janela.value?.close();
};

const voltar = () => {
  janela.value?.close();
  emit('voltar');
};

// A faixa azul-clara corre contínua do primeiro ao último dia; nas pontas ela entra só
// pela metade que encosta no resto da faixa, atrás do círculo.
const faixaDoDia = dia => {
  const { de, ate } = fim.value || {};
  if (!de || de === ate) return '';
  if (dia.meio) {
    return [
      'bg-n-blue-3',
      dia.comecoDaLinha && 'rounded-s-full',
      dia.fimDaLinha && 'rounded-e-full',
    ];
  }
  if (dia.dia === de && !dia.fimDaLinha) {
    return 'bg-gradient-to-r from-transparent from-50% to-n-blue-3 to-50%';
  }
  if (dia.dia === ate && !dia.comecoDaLinha) {
    return 'bg-gradient-to-l from-transparent from-50% to-n-blue-3 to-50%';
  }
  return '';
};
const classesDoDia = dia => {
  if (dia.ponta) return 'bg-n-brand text-white font-semibold';
  if (dia.meio) return 'bg-transparent text-n-blue-12 font-medium';
  if (dia.futuro) return 'bg-transparent text-n-slate-9 cursor-not-allowed';
  return [
    'bg-transparent text-n-slate-12 hover:bg-n-alpha-2',
    dia.hoje
      ? 'font-semibold outline outline-1 -outline-offset-1 outline-n-slate-7'
      : '',
  ];
};

defineExpose({ abrir });
</script>

<template>
  <Dialog
    ref="janela"
    width="sm"
    mobile-margin
    :title="t('LISTA_DE_CONVERSAS.PERIODO.DATAS_TITULO')"
    :description="t('LISTA_DE_CONVERSAS.PERIODO.DATAS_AJUDA')"
    @confirm="aplicar"
  >
    <div class="flex flex-col gap-3" data-escolher-as-datas>
      <div class="flex items-center justify-between">
        <button
          type="button"
          data-mes-anterior
          :aria-label="t('LISTA_DE_CONVERSAS.PERIODO.MES_ANTERIOR')"
          class="flex items-center justify-center p-0 bg-transparent border-0 rounded-lg size-11 text-n-slate-12 hover:bg-n-alpha-2"
          @click="mudarMes(-1)"
        >
          <span class="i-lucide-chevron-left size-5" aria-hidden="true" />
        </button>
        <p class="m-0 text-sm font-semibold text-n-slate-12" aria-live="polite">
          {{ nomeDoMes }}
        </p>
        <button
          type="button"
          data-mes-seguinte
          :disabled="noUltimoMes"
          :aria-label="t('LISTA_DE_CONVERSAS.PERIODO.MES_SEGUINTE')"
          class="flex items-center justify-center p-0 bg-transparent border-0 rounded-lg size-11 text-n-slate-12 hover:enabled:bg-n-alpha-2 disabled:opacity-40 disabled:cursor-not-allowed"
          @click="mudarMes(1)"
        >
          <span class="i-lucide-chevron-right size-5" aria-hidden="true" />
        </button>
      </div>
      <div class="grid grid-cols-7 gap-0.5">
        <abbr
          v-for="(diaDaSemana, indice) in semana"
          :key="indice"
          :title="diaDaSemana.longa"
          class="pb-1 text-xs font-medium text-center no-underline text-n-slate-11"
        >
          {{ diaDaSemana.curta }}
        </abbr>
      </div>
      <div ref="grade" class="grid grid-cols-7 gap-y-0.5">
        <template v-for="dia in dias" :key="dia.chave">
          <span v-if="dia.vazio" aria-hidden="true" />
          <span v-else class="flex justify-center" :class="faixaDoDia(dia)">
            <button
              type="button"
              :data-dia="dia.dia"
              :disabled="dia.futuro"
              :tabindex="dia.dia === foco ? 0 : -1"
              :aria-label="
                dia.futuro
                  ? t('LISTA_DE_CONVERSAS.PERIODO.DIA_INDISPONIVEL', {
                      dia: dia.nome,
                    })
                  : dia.nome
              "
              :aria-pressed="dia.ponta || dia.meio"
              :aria-current="dia.hoje ? 'date' : undefined"
              class="flex items-center justify-center p-0 text-sm border-0 rounded-full size-11"
              :class="classesDoDia(dia)"
              @click="tocar(dia.dia)"
              @keydown="teclar($event, dia.dia)"
            >
              {{ dia.numero }}
            </button>
          </span>
        </template>
      </div>
      <!-- Sempre montado, para o leitor de tela anunciar o resumo a cada toque. -->
      <div aria-live="polite">
        <p
          v-if="resumo"
          data-resumo-das-datas
          class="px-3 py-2.5 m-0 text-sm rounded-lg bg-n-alpha-2 text-n-slate-12"
        >
          {{ resumo }}
        </p>
      </div>
    </div>
    <template #footer>
      <div class="flex items-center justify-end w-full gap-2">
        <button
          type="button"
          data-voltar-ao-menu
          class="px-4 text-sm font-medium bg-transparent border-0 rounded-lg min-h-11 text-n-slate-12 hover:bg-n-alpha-2"
          @click="voltar"
        >
          {{ t('LISTA_DE_CONVERSAS.PERIODO.VOLTAR') }}
        </button>
        <button
          type="submit"
          data-mostrar-conversas
          :disabled="!fim"
          class="px-4 text-sm font-semibold text-white border-0 rounded-lg min-h-11 bg-n-brand hover:enabled:bg-n-brand/90 disabled:opacity-50 disabled:cursor-not-allowed"
        >
          {{ t('LISTA_DE_CONVERSAS.PERIODO.MOSTRAR') }}
        </button>
      </div>
    </template>
  </Dialog>
</template>
