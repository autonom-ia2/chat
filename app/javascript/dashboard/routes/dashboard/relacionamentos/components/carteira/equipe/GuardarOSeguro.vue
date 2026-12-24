<script setup>
import {
  computed,
  nextTick,
  reactive,
  ref,
  useId,
  useTemplateRef,
  watch,
} from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import ChoiceSelect from 'dashboard/components-next/choice-select/ChoiceSelect.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import {
  CLASSE_DO_CAMPO,
  anelDoCampo,
} from 'dashboard/routes/dashboard/autonomia/agentes/utils/campo';
import { TIPOS_DE_SEGURO, chaveDoTipo } from '../../../carteira/tiposDeSeguro';
import { useTextosDoSeguro } from '../../../carteira/useTextosDoSeguro';
import EscolherPdf from '../EscolherPdf.vue';
import SoltarPdf from '../SoltarPdf.vue';

// #4148 — guardar o seguro que falta, sem sair da conversa: um toque no PDF que
// o cliente mandou (ou no do aparelho), o sistema lê e guarda. Só o que não deu
// para achar no PDF vira pergunta. Com `soOPdf`, o seguro já está na carteira e
// só falta o PDF dele: a mesma escolha, sem leitura nem pergunta.
const props = defineProps({
  // 'escolher' | 'lendo' | 'guardando' | 'falta'
  etapa: { type: String, default: 'escolher' },
  soOPdf: { type: Boolean, default: false },
  // O PDF que está no seguro não serve: o que falta é outro.
  outroPdf: { type: Boolean, default: false },
  nome: { type: String, default: '' },
  // Os PDFs da conversa: [{ id, nome, quando, doCliente }]
  arquivos: { type: Array, default: () => [] },
  naoLeu: { type: Boolean, default: false },
  // Os campos que o PDF não trouxe: 'tipo', 'seguradora', 'termina'.
  faltam: { type: Array, default: () => [] },
  ocupado: { type: Boolean, default: false },
});
const emit = defineEmits(['arquivo', 'completar', 'fechou']);

const PRIMEIROS = 3;

const { t } = useI18n();
const tg = (chave, valores) =>
  t(`SEGURO_COM_A_EQUIPE.GUARDAR.${chave}`, valores);
const campo = chave => t(`RELACIONAMENTOS_CARTEIRA.CAMPOS.${chave}`);
const td = (chave, valores) =>
  t(`RELACIONAMENTOS_CARTEIRA.DE_FORA.${chave}`, valores);
const textos = useTextosDoSeguro();
const dialogo = useTemplateRef('dialogo');
const titulo = useTemplateRef('titulo');
const id = useId();
const verTodos = ref(false);
const campos = reactive({ tipo: '', seguradora: '', termina: '' });
const tentou = ref(false);

const aVista = computed(() =>
  verTodos.value ? props.arquivos : props.arquivos.slice(0, PRIMEIROS)
);
const opcoesDeTipo = computed(() =>
  TIPOS_DE_SEGURO.map(value => ({ value, label: t(chaveDoTipo(value)) }))
);
// A frase embaixo do título, no passo em que ela diz o que fazer.
const recusou = computed(() => props.etapa === 'escolher' && props.naoLeu);
const apoioDaEscolha = computed(() =>
  tg(props.soOPdf ? 'APOIO_DO_PDF' : 'APOIO')
);
const tituloDaJanela = computed(() => {
  if (props.outroPdf) return tg('TITULO_DO_PDF_CERTO');
  if (props.soOPdf) return tg('TITULO_DO_PDF');
  return props.nome
    ? tg('TITULO', { nome: props.nome })
    : tg('TITULO_SEM_NOME');
});
const TRABALHANDO = { lendo: 'LENDO', guardando: 'GUARDANDO' };
const apoio = computed(() => {
  if (props.etapa === 'falta') return tg('FALTA');
  if (recusou.value) return tg('NAO_LEU');
  return props.etapa === 'escolher' && props.arquivos.length
    ? apoioDaEscolha.value
    : '';
});
const pede = nome => props.faltam.includes(nome);
const escritos = computed(() =>
  [
    {
      nome: 'seguradora',
      tipo: 'text',
      rotulo: campo('SEGURADORA'),
      falta: td('FALTA_SEGURADORA'),
    },
    {
      nome: 'termina',
      tipo: 'date',
      rotulo: tg('TERMINA'),
      falta: td('FALTA_TERMINA'),
    },
  ].filter(({ nome }) => pede(nome))
);
const falta = nome => tentou.value && pede(nome) && !campos[nome].trim();
watch(
  () => props.faltam,
  () => {
    tentou.value = false;
  }
);

const guardar = () => {
  if (props.etapa !== 'falta' || props.ocupado) return;
  tentou.value = true;
  if (props.faltam.some(falta)) return;
  emit(
    'completar',
    Object.fromEntries(props.faltam.map(nome => [nome, campos[nome].trim()]))
  );
};

defineExpose({
  abrir: async () => {
    Object.assign(campos, { tipo: '', seguradora: '', termina: '' });
    verTodos.value = false;
    dialogo.value?.open();
    await nextTick();
    titulo.value?.focus();
  },
  fechar: () => dialogo.value?.close(),
});
</script>

<template>
  <Dialog
    ref="dialogo"
    width="lg"
    overflow-y-auto
    :labelled-by="`${id}-titulo`"
    :show-cancel-button="false"
    :show-confirm-button="false"
    @confirm="guardar"
    @close="emit('fechou')"
  >
    <div class="flex flex-col gap-4" data-guardar-o-seguro :data-etapa="etapa">
      <div class="flex flex-col gap-2">
        <div class="flex items-start justify-between gap-3">
          <h3
            :id="`${id}-titulo`"
            ref="titulo"
            tabindex="-1"
            class="m-0 text-lg font-semibold leading-7 outline-none text-n-slate-12"
          >
            {{ tituloDaJanela }}
          </h3>
          <button
            type="button"
            :aria-label="tg('FECHAR')"
            class="inline-flex items-center justify-center p-0 -my-2 bg-transparent border-0 -me-3 rounded-xl size-11 shrink-0 text-n-slate-11 hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
            @click="dialogo?.close()"
          >
            <span class="i-lucide-x size-5" aria-hidden="true" />
          </button>
        </div>
        <p
          v-if="apoio"
          :role="recusou ? 'alert' : undefined"
          class="m-0 text-base text-pretty"
          :class="recusou ? 'text-n-ruby-11' : 'text-n-slate-11'"
        >
          {{ apoio }}
        </p>
      </div>
      <p
        v-if="TRABALHANDO[etapa]"
        role="status"
        aria-busy="true"
        class="flex items-center justify-center gap-2 p-8 m-0 text-base border rounded-xl border-n-weak bg-n-solid-1 text-n-slate-12"
      >
        <span
          class="i-lucide-loader-circle size-5 shrink-0 animate-spin motion-reduce:animate-none text-n-blue-11"
          aria-hidden="true"
        />
        <span class="text-pretty">{{ tg(TRABALHANDO[etapa]) }}</span>
      </p>
      <template v-else-if="etapa === 'falta'">
        <div v-if="pede('tipo')" class="flex flex-col">
          <label
            :for="`${id}-tipo`"
            class="mb-2 text-sm font-medium text-n-slate-12"
          >
            {{ campo('TIPO') }}
          </label>
          <ChoiceSelect
            v-model="campos.tipo"
            variante="campo"
            class="w-full"
            :trigger-id="`${id}-tipo`"
            :options="opcoesDeTipo"
            :aria-label="campo('TIPO')"
            :placeholder="td('ESCOLHA')"
            :invalid="falta('tipo')"
            :described-by="falta('tipo') ? `${id}-falta-tipo` : undefined"
          />
          <p
            v-if="falta('tipo')"
            :id="`${id}-falta-tipo`"
            role="alert"
            class="m-0 mt-1 text-sm text-n-ruby-11"
          >
            {{ td('FALTA_TIPO') }}
          </p>
        </div>
        <div
          v-for="escrito in escritos"
          :key="escrito.nome"
          class="flex flex-col"
        >
          <label
            :for="`${id}-${escrito.nome}`"
            class="mb-2 text-sm font-medium text-n-slate-12"
          >
            {{ escrito.rotulo }}
          </label>
          <input
            :id="`${id}-${escrito.nome}`"
            v-model="campos[escrito.nome]"
            :type="escrito.tipo"
            autocomplete="off"
            :data-campo="escrito.nome"
            :aria-invalid="falta(escrito.nome)"
            :aria-describedby="
              falta(escrito.nome) ? `${id}-falta-${escrito.nome}` : undefined
            "
            class="reset-base block"
            :class="[CLASSE_DO_CAMPO, anelDoCampo(falta(escrito.nome))]"
          />
          <p
            v-if="falta(escrito.nome)"
            :id="`${id}-falta-${escrito.nome}`"
            role="alert"
            class="m-0 mt-1 text-sm text-n-ruby-11"
          >
            {{ escrito.falta }}
          </p>
        </div>
        <Button
          size="lg"
          type="submit"
          class="w-full mt-2 !rounded-xl"
          data-guardar
          :label="tg('BOTAO')"
          :is-loading="ocupado"
          :disabled="ocupado"
        />
      </template>
      <template v-else>
        <template v-if="arquivos.length">
          <section class="flex flex-col gap-2" :aria-labelledby="`${id}-pdfs`">
            <h4
              :id="`${id}-pdfs`"
              class="m-0 text-sm font-medium text-n-slate-12"
            >
              {{ tg('DA_CONVERSA') }}
            </h4>
            <ul
              class="p-0 m-0 overflow-hidden list-none border divide-y rounded-xl border-n-weak divide-n-weak"
            >
              <li v-for="arquivo in aVista" :key="arquivo.id">
                <button
                  type="button"
                  :data-pdf="arquivo.id"
                  class="flex items-center w-full gap-2 px-4 py-3 rounded-none min-h-11 text-start hover:bg-n-alpha-1 focus-visible:outline focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-n-brand"
                  @click="emit('arquivo', { anexoId: arquivo.id })"
                >
                  <span
                    class="i-lucide-file-text size-5 shrink-0 text-n-blue-11"
                    aria-hidden="true"
                  />
                  <span class="flex flex-col flex-1 min-w-0">
                    <span
                      class="text-base break-words line-clamp-2 text-n-slate-12"
                    >
                      {{ arquivo.nome }}
                    </span>
                    <span class="text-sm text-n-slate-11">
                      {{
                        td(arquivo.doCliente ? 'DO_CLIENTE' : 'DA_CORRETORA', {
                          data: textos.dataInteira(arquivo.quando),
                        })
                      }}
                    </span>
                  </span>
                  <span
                    class="i-lucide-chevron-right rtl:rotate-180 size-5 shrink-0 text-n-slate-10"
                    aria-hidden="true"
                  />
                </button>
              </li>
            </ul>
            <Button
              v-if="aVista.length < arquivos.length"
              link
              type="button"
              class="self-start min-h-11"
              data-ver-todos
              :label="td('VER_MAIS', { n: arquivos.length - PRIMEIROS })"
              @click="verTodos = true"
            />
          </section>
          <EscolherPdf
            class="[&_button]:!rounded-xl"
            @arquivo="emit('arquivo', { arquivo: $event })"
          />
        </template>
        <SoltarPdf
          v-else
          :apoio="apoioDaEscolha"
          @arquivo="emit('arquivo', { arquivo: $event })"
        />
      </template>
    </div>
  </Dialog>
</template>
