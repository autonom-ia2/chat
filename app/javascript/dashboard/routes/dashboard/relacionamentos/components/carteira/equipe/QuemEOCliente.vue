<script setup>
import { computed, nextTick, ref, useId, useTemplateRef, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useResizeObserver } from '@vueuse/core';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import { formatarCnpj, formatarCpf } from '../../../ficha/formatos';
import CampoDeBusca from '../../lista/CampoDeBusca.vue';
import LinhaDoCliente from './LinhaDoCliente.vue';

// #4148 — "Quem é este cliente?": a lista já abre com quem se parece com o que
// ele escreveu; a busca acha qualquer outro da carteira. Quem não está nela
// ganha o seguro ali mesmo ("Guardar o seguro"). Só quando ninguém tem o CPF da
// pessoa escolhida, o campo aparece, com ela sozinha na tela.
const props = defineProps({
  // (termo) => Promise<{ clientes: [{ id, nome, foto, seguro, apoliceId, empresa, faltaDocumento, finalDoDocumento, soDaConversa }], haMais }>.
  // Termo vazio: os parecidos.
  buscar: { type: Function, required: true },
  ocupado: { type: Boolean, default: false },
  documentoErrado: { type: Boolean, default: false },
  // A conta lê PDF: dá para guardar o seguro de quem não está na carteira.
  podeGuardar: { type: Boolean, default: true },
});
const emit = defineEmits(['escolheu', 'guardar', 'corrigindo']);

const { t } = useI18n();
const te = (chave, valores) =>
  t(`SEGURO_COM_A_EQUIPE.ESCOLHER.${chave}`, valores);
const dialogo = useTemplateRef('dialogo');
const titulo = useTemplateRef('titulo');
const campoDoDocumento = useTemplateRef('campoDoDocumento');
const grupo = useId();
const idDoTitulo = useId();
const idDoDocumento = useId();
const idDaAjuda = useId();

const termo = ref('');
const achados = ref([]);
const haMais = ref(false);
const procurando = ref(false);
const falhou = ref(false);
const escolhido = ref(null);
const documento = ref('');
let pedido = 0;

// O CPF que ele mandou na conversa e não está em cadastro nenhum: dito uma vez,
// no alto, porque não diz qual deles ele é.
const finalQueEleMandou = computed(
  () => achados.value.find(({ soDaConversa }) => soDaConversa)?.finalDoDocumento
);
const fraseDaLista = computed(() => {
  const chave = termo.value ? 'ACHADOS' : 'PARECIDOS';
  return finalQueEleMandou.value
    ? te(`${chave}_COM_CPF`, { final: finalQueEleMandou.value })
    : te(chave);
});

const procurar = async () => {
  pedido += 1;
  const meu = pedido;
  procurando.value = true;
  falhou.value = false;
  try {
    const resposta = await props.buscar(termo.value.trim());
    if (meu !== pedido) return;
    achados.value = resposta.clientes;
    haMais.value = resposta.haMais;
    // Quem continua na lista fica escolhido, com o seguro que ela mostra agora.
    escolhido.value =
      resposta.clientes.find(({ id }) => id === escolhido.value?.id) ?? null;
  } catch {
    if (meu !== pedido) return;
    achados.value = [];
    falhou.value = true;
  } finally {
    if (meu === pedido) procurando.value = false;
  }
};
const aoBuscar = valor => {
  termo.value = valor;
  procurar();
};

// A lista rola por dentro: enquanto houver alguém abaixo do corte, o pé dela diz
// isso. "Não é nenhum destes" só vem depois de todos terem aparecido.
const SOBRA_PX = 8;
const lista = useTemplateRef('lista');
const temAbaixo = ref(false);
const medir = () => {
  const el = lista.value;
  temAbaixo.value =
    Boolean(el) && el.scrollHeight - el.clientHeight - el.scrollTop > SOBRA_PX;
};
useResizeObserver(lista, medir);
watch([achados, lista], medir, { flush: 'post' });
// O último toque em "Ver mais clientes" não vale no botão que nasce no lugar.
const TOQUE_REPETIDO_MS = 1000;
let acabouEm = 0;
watch(temAbaixo, () => {
  acabouEm = Date.now();
});
const nenhumDestes = () => {
  if (Date.now() - acabouEm >= TOQUE_REPETIDO_MS) emit('guardar');
};
const verMais = () => {
  const { top, bottom } = lista.value.getBoundingClientRect();
  const cortado = [...lista.value.children].find(
    item => item.getBoundingClientRect().bottom > bottom
  );
  if (!cortado) return;
  cortado.querySelector('input').focus({ preventScroll: true });
  lista.value.scrollBy({ top: cortado.getBoundingClientRect().top - top });
};

const pedindoDocumento = computed(() =>
  Boolean(escolhido.value?.faltaDocumento)
);
const semNinguem = computed(
  () => !procurando.value && !falhou.value && !achados.value.length
);
// Só depois de procurar: antes disso, a busca é o caminho.
const naoEstaNaCarteira = computed(
  () => semNinguem.value && Boolean(termo.value.trim())
);
const primeiroNome = ({ nome }) => nome.trim().split(' ')[0];
const rotuloDoDocumento = computed(() =>
  escolhido.value?.empresa
    ? te('CNPJ')
    : te('CPF', { nome: primeiroNome(escolhido.value) })
);
const fraseDaAjuda = computed(() => {
  if (!props.documentoErrado) return te('AJUDA');
  return te(escolhido.value?.empresa ? 'CNPJ_ERRADO' : 'CPF_ERRADO');
});
const aoEscreverDocumento = evento => {
  const formatar = escolhido.value.empresa ? formatarCnpj : formatarCpf;
  documento.value = formatar(evento.target.value);
  evento.target.value = documento.value;
  emit('corrigindo');
};

const escolher = async cliente => {
  escolhido.value = cliente;
  documento.value = '';
  emit('corrigindo');
  if (!cliente?.faltaDocumento) return;
  await nextTick();
  campoDoDocumento.value?.focus();
};
const pronto = computed(
  () =>
    Boolean(escolhido.value) &&
    (!escolhido.value.faltaDocumento || Boolean(documento.value.trim()))
);
const confirmar = () => {
  if (pronto.value && !props.ocupado)
    emit('escolheu', { ...escolhido.value, documento: documento.value });
};

defineExpose({
  abrir: async () => {
    termo.value = '';
    achados.value = [];
    escolhido.value = null;
    dialogo.value?.open();
    procurar();
    await nextTick();
    titulo.value?.focus();
  },
  fechar: () => dialogo.value?.close(),
});
</script>

<template>
  <Dialog
    ref="dialogo"
    type="edit"
    width="md"
    overflow-y-auto
    :labelled-by="idDoTitulo"
    @confirm="confirmar"
  >
    <div class="flex flex-col gap-4" data-quem-e-o-cliente>
      <h3
        :id="idDoTitulo"
        ref="titulo"
        tabindex="-1"
        class="m-0 text-lg font-semibold leading-7 outline-none text-n-slate-12"
      >
        {{ te('TITULO') }}
      </h3>
      <template v-if="pedindoDocumento">
        <div
          class="flex items-center gap-3 p-4 border rounded-xl border-n-weak"
        >
          <LinhaDoCliente :cliente="escolhido" />
          <Button
            link
            type="button"
            class="min-h-11 shrink-0"
            data-trocar
            :label="te('TROCAR')"
            @click="escolher(null)"
          />
        </div>
        <div class="flex flex-col">
          <label
            :for="idDoDocumento"
            class="mb-2 text-sm font-medium text-n-slate-12"
          >
            {{ rotuloDoDocumento }}
          </label>
          <input
            :id="idDoDocumento"
            ref="campoDoDocumento"
            :value="documento"
            type="text"
            inputmode="numeric"
            autocomplete="off"
            data-documento
            :aria-describedby="idDaAjuda"
            :aria-invalid="documentoErrado"
            class="reset-base block w-full h-11 px-3 mb-1 text-base border-0 rounded-lg bg-n-solid-1 text-n-slate-12 outline outline-1 -outline-offset-1 focus:outline-2"
            :class="
              documentoErrado
                ? 'outline-n-ruby-8 focus:outline-n-ruby-9'
                : 'outline-n-strong focus:outline-n-brand'
            "
            @input="aoEscreverDocumento"
          />
          <p
            :id="idDaAjuda"
            :role="documentoErrado ? 'alert' : undefined"
            class="m-0 text-sm"
            :class="documentoErrado ? 'text-n-ruby-11' : 'text-n-slate-11'"
          >
            {{ fraseDaAjuda }}
          </p>
        </div>
      </template>
      <template v-else>
        <CampoDeBusca
          class="[&>input]:!h-11"
          :model-value="termo"
          :placeholder="te('PLACEHOLDER')"
          :rotulo="te('BUSCA')"
          @update:model-value="aoBuscar"
        />
        <p v-if="falhou" role="alert" class="m-0 text-base text-n-ruby-11">
          {{ te('ERRO') }}
        </p>
        <p
          v-else-if="procurando && !achados.length"
          role="status"
          class="m-0 text-base text-n-slate-11"
        >
          {{ te('PROCURANDO') }}
        </p>
        <div v-else-if="semNinguem" role="status" class="flex flex-col">
          <p class="m-0 text-base break-words text-n-slate-12">
            {{
              naoEstaNaCarteira
                ? te('NINGUEM', { termo: termo.trim() })
                : te('COMECE')
            }}
          </p>
          <Button
            v-if="podeGuardar && !naoEstaNaCarteira"
            link
            type="button"
            class="self-start mt-1 min-h-11"
            data-nenhum
            :label="te('GUARDAR')"
            @click="emit('guardar')"
          />
        </div>
        <fieldset v-else class="min-w-0 p-0 m-0 border-0">
          <legend
            class="p-0 mb-2 text-sm leading-5 text-pretty text-n-slate-11"
          >
            {{ fraseDaLista }}
          </legend>
          <!-- A lista rola por dentro: o botão fica sempre à vista. -->
          <ul
            ref="lista"
            class="flex flex-col gap-4 p-1 -m-1 overflow-y-auto list-none motion-safe:scroll-smooth sm:gap-6"
            :class="
              finalQueEleMandou
                ? 'max-h-[max(10rem,calc(100dvh-26.75rem))] sm:max-h-[max(10rem,calc(100dvh-22.25rem))]'
                : 'max-h-[max(10rem,calc(100dvh-25.5rem))] sm:max-h-[max(10rem,calc(100dvh-21rem))]'
            "
            @scroll.passive="medir"
          >
            <li v-for="cliente in achados" :key="cliente.id">
              <label
                class="relative flex items-center p-4 border cursor-pointer rounded-xl has-[:focus-visible]:outline has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-n-brand"
                :class="
                  escolhido?.id === cliente.id
                    ? 'border-n-brand bg-n-blue-2'
                    : 'border-n-slate-7 hover:bg-n-alpha-1'
                "
              >
                <input
                  type="radio"
                  class="sr-only"
                  :name="grupo"
                  :checked="escolhido?.id === cliente.id"
                  :data-cliente="cliente.id"
                  @change="escolher(cliente)"
                />
                <LinhaDoCliente :cliente="cliente">
                  <span
                    class="size-5 shrink-0"
                    :class="
                      escolhido?.id === cliente.id
                        ? 'i-lucide-check-circle-2 text-n-blue-11'
                        : 'i-lucide-circle text-n-slate-9'
                    "
                    aria-hidden="true"
                  />
                </LinhaDoCliente>
              </label>
            </li>
          </ul>
          <!-- A altura é a mesma nos três: a janela não pula no fim da lista. -->
          <div class="flex items-center mt-2 min-h-11">
            <Button
              v-if="temAbaixo"
              link
              type="button"
              icon="i-lucide-chevron-down"
              class="min-h-11"
              data-ver-mais
              :label="te('VER_MAIS')"
              @click="verMais"
            />
            <p v-else-if="haMais" class="m-0 text-sm text-n-slate-11">
              {{ te('HA_MAIS') }}
            </p>
            <Button
              v-else-if="podeGuardar"
              link
              type="button"
              class="min-h-11"
              data-nenhum
              :label="te('NENHUM_DESTES')"
              @click="nenhumDestes"
            />
          </div>
        </fieldset>
      </template>
    </div>
    <template #footer>
      <div class="flex flex-col-reverse w-full gap-3 sm:flex-row">
        <Button
          slate
          faded
          size="lg"
          type="button"
          class="w-full !rounded-xl"
          :label="te('VOLTAR')"
          @click="dialogo?.close()"
        />
        <Button
          v-if="falhou"
          size="lg"
          type="button"
          class="w-full !rounded-xl"
          data-tentar
          :label="t('SEGURO_COM_A_EQUIPE.TENTAR_DE_NOVO')"
          @click="procurar"
        />
        <Button
          v-else-if="podeGuardar && naoEstaNaCarteira"
          size="lg"
          type="button"
          class="w-full !rounded-xl"
          data-guardar
          :label="te('GUARDAR')"
          @click="emit('guardar')"
        />
        <Button
          v-else-if="achados.length"
          size="lg"
          type="submit"
          class="w-full !rounded-xl"
          data-confirmar
          :label="te('CONFIRMAR')"
          :is-loading="ocupado"
          :disabled="!pronto || ocupado"
        />
      </div>
    </template>
  </Dialog>
</template>
