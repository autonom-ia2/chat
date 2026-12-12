<script setup>
// #3614 — apagar um canal diz o que vai junto (app/models/inbox.rb: conversas, campanhas, modelos, ligação com o funil) e,
// no WhatsApp do celular, oferece antes a saída de quem só vai trocar de celular; num canal com problema, o conserto. "Não apagar" é o principal; apagar pede a
// caixa marcada. Falhou: nada foi apagado, a janela fica aberta e o mesmo botão tenta de novo.
import { computed, nextTick, ref, shallowRef, unref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useStore } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import { INBOX_TYPES, ehWhatsappDoCelular } from 'dashboard/helper/inbox';
import { nomeEEndereco } from './estadoDoCanal';
import PedirAjudaAEquipe from './conectar/PedirAjudaAEquipe.vue';

// #3651: quem apaga o canal no meio da jornada de conectar volta para o começo dela.
const emit = defineEmits(['apagou']);
const { t } = useI18n();
const store = useStore();
const router = useRouter();

const dialogRef = ref(null);
const caixa = ref(null);
const entendi = ref(false);
const apagando = ref(false);
const erro = ref(false);
// Da segunda falha seguida em diante, o pedido de ajuda à equipe aparece junto do aviso: nunca fica sem saída.
const falhas = ref(0);

const nome = computed(() =>
  caixa.value ? nomeEEndereco(caixa.value).nome : ''
);
const doCelular = computed(() => ehWhatsappDoCelular(caixa.value));
// Modelos de mensagem só existem no WhatsApp (os do celular e os da Meta).
const temModelos = computed(
  () => doCelular.value || caixa.value?.channel_type === INBOX_TYPES.WHATSAPP
);
const itens = computed(() => [
  'CONVERSAS',
  'CAMPANHAS',
  ...(temModelos.value ? ['MODELOS'] : []),
  'FUNIL',
]);

// Canal com problema que a pessoa pode resolver: o { rotulo, destino } do botão do cartão, ainda reativo.
const consertoDoCartao = shallowRef(null);
const conserto = computed(() => unref(consertoDoCartao.value));
// #3651: `recomecar` é o canal recém-criado, que nunca conectou e não tem conversa (quem digitou o número errado). A
// janela diz só isso: sem a lista do que vai junto e sem a caixa de marcar, que assustam quem não tem nada a perder.
const recomecar = ref(false);
const rodape = ref(null);
const abrir = (alvo, comConserto = null, opcoes = {}) => {
  caixa.value = alvo;
  consertoDoCartao.value = comConserto;
  recomecar.value = Boolean(opcoes.recomecar);
  entendi.value = false;
  erro.value = false;
  falhas.value = 0;
  apagando.value = false;
  dialogRef.value?.open();
  // A saída segura recebe o foco: Enter ou espaço logo de cara não apagam nada.
  if (!recomecar.value)
    nextTick(() => rodape.value?.querySelector('[data-nao-apagar]')?.focus());
};
defineExpose({ abrir });
const fechar = () => dialogRef.value?.close();

const irPara = destino => {
  if (apagando.value) return;
  fechar();
  router.push(destino);
};
const conectarOutroCelular = () =>
  irPara({
    name: 'settings_inbox_show',
    params: { inboxId: caixa.value.id, tab: 'connection' },
  });
// Canal com problema mostra o conserto (o WhatsApp do celular que caiu: "Conectar de novo"); o que funciona e é do
// celular mostra a saída de quem só vai trocar de aparelho.
const mostraConserto = computed(() => Boolean(conserto.value));
const mostraTrocarCelular = computed(
  () => doCelular.value && !mostraConserto.value
);
const podeApagar = computed(() => entendi.value || recomecar.value);

const apagar = async () => {
  if (!podeApagar.value || apagando.value) return;
  apagando.value = true;
  erro.value = false;
  const { id } = caixa.value;
  const apagado = nome.value;
  try {
    await store.dispatch('inboxes/delete', id);
    fechar();
    useAlert(
      recomecar.value
        ? t('CANAIS_DE_ATENDIMENTO.APAGAR.RECOMECAR.SUCESSO', { nome: apagado })
        : t('CANAIS_DE_ATENDIMENTO.APAGAR.SUCESSO', { nome: apagado })
    );
    emit('apagou', id);
  } catch {
    erro.value = true;
    falhas.value += 1;
  } finally {
    apagando.value = false;
  }
};
</script>

<template>
  <Dialog
    ref="dialogRef"
    type="alert"
    width="lg"
    mobile-margin
    :close-on-outside-click="false"
    :disable-close="apagando"
    :title="
      recomecar
        ? $t('CANAIS_DE_ATENDIMENTO.APAGAR.RECOMECAR.TITULO', { nome })
        : $t('CANAIS_DE_ATENDIMENTO.APAGAR.TITULO', { nome })
    "
    @confirm="apagar"
  >
    <div
      v-if="caixa && recomecar"
      class="flex flex-col gap-4"
      data-apagar-canal
      data-recomecar
    >
      <p class="mb-0 text-base leading-relaxed text-n-slate-12">
        {{ $t('CANAIS_DE_ATENDIMENTO.APAGAR.RECOMECAR.TEXTO') }}
      </p>
      <p
        v-if="erro"
        role="alert"
        data-erro
        class="flex items-start gap-2 p-3 mb-0 text-sm rounded-lg bg-n-ruby-2 text-n-ruby-11"
      >
        <span
          class="i-lucide-circle-alert size-4 shrink-0 mt-0.5"
          aria-hidden="true"
        />
        {{ $t('CANAIS_DE_ATENDIMENTO.APAGAR.RECOMECAR.ERRO') }}
      </p>
      <PedirAjudaAEquipe
        v-if="erro && falhas > 1"
        discreto
        prefixo="CANAIS_DE_ATENDIMENTO.CANAL.SUPORTE"
        motivo="APAGAR"
        :caixa="caixa"
      />
    </div>
    <div v-else-if="caixa" class="flex flex-col gap-4" data-apagar-canal>
      <div
        v-if="mostraTrocarCelular"
        data-trocar-celular
        class="flex flex-col gap-3 p-4 border rounded-xl border-n-blue-5 bg-n-blue-2"
      >
        <div class="flex items-start gap-3">
          <span
            class="i-lucide-smartphone size-5 shrink-0 text-n-blue-11 mt-0.5"
            aria-hidden="true"
          />
          <div class="flex flex-col gap-1">
            <p class="mb-0 text-sm font-semibold text-n-slate-12">
              {{ $t('CANAIS_DE_ATENDIMENTO.APAGAR.TROCAR_CELULAR.TITULO') }}
            </p>
            <p class="mb-0 text-sm text-n-slate-11">
              {{ $t('CANAIS_DE_ATENDIMENTO.APAGAR.TROCAR_CELULAR.TEXTO') }}
            </p>
          </div>
        </div>
        <Button
          type="button"
          data-conectar-outro
          :label="$t('CANAIS_DE_ATENDIMENTO.APAGAR.TROCAR_CELULAR.BOTAO')"
          icon="i-lucide-qr-code"
          variant="faded"
          class="self-start min-h-11"
          :disabled="apagando"
          @click="conectarOutroCelular"
        />
      </div>

      <div
        v-if="mostraConserto"
        data-consertar-em-vez
        class="flex flex-col gap-3 p-4 border rounded-xl border-n-blue-5 bg-n-blue-2"
      >
        <div class="flex items-start gap-3">
          <span
            class="i-ri-tools-line size-5 shrink-0 text-n-blue-11 mt-0.5"
            aria-hidden="true"
          />
          <div class="flex flex-col gap-1">
            <p class="mb-0 text-sm font-semibold text-n-slate-12">
              {{ $t('CANAIS_DE_ATENDIMENTO.APAGAR.CONSERTAR.TITULO') }}
            </p>
            <p class="mb-0 text-sm text-n-slate-11">
              {{ $t('CANAIS_DE_ATENDIMENTO.APAGAR.CONSERTAR.TEXTO') }}
            </p>
          </div>
        </div>
        <Button
          type="button"
          data-consertar
          :label="conserto.rotulo"
          variant="faded"
          class="self-start min-h-11"
          :disabled="apagando"
          @click="irPara(conserto.destino)"
        />
      </div>

      <div class="flex flex-col gap-2">
        <p class="mb-0 text-sm font-semibold text-n-slate-12">
          {{ $t('CANAIS_DE_ATENDIMENTO.APAGAR.VAI_JUNTO') }}
        </p>
        <ul class="flex flex-col gap-1.5 mb-0 ps-0 list-none" data-vai-junto>
          <li
            v-for="item in itens"
            :key="item"
            class="flex items-start gap-2 text-sm text-n-slate-11"
          >
            <span
              class="i-lucide-x size-4 shrink-0 text-n-ruby-11 mt-0.5"
              aria-hidden="true"
            />
            {{ $t(`CANAIS_DE_ATENDIMENTO.APAGAR.ITENS.${item}`) }}
          </li>
        </ul>
        <p class="flex items-start gap-2 mt-1 mb-0 text-sm text-n-slate-11">
          <span
            class="i-lucide-check size-4 shrink-0 text-n-teal-11 mt-0.5"
            aria-hidden="true"
          />
          {{ $t('CANAIS_DE_ATENDIMENTO.APAGAR.FICA') }}
        </p>
        <p class="mb-0 text-sm font-semibold text-n-ruby-11">
          {{ $t('CANAIS_DE_ATENDIMENTO.APAGAR.SEM_VOLTA') }}
        </p>
      </div>

      <label
        class="flex items-center gap-3 px-3 border rounded-lg cursor-pointer min-h-11 border-n-strong"
        data-entendi
      >
        <Checkbox v-model="entendi" :disabled="apagando" />
        <span class="text-sm text-n-slate-12">
          {{ $t('CANAIS_DE_ATENDIMENTO.APAGAR.ENTENDI') }}
        </span>
      </label>
      <p v-if="!entendi" class="-mt-2 mb-0 text-xs text-n-slate-11" data-marque>
        {{ $t('CANAIS_DE_ATENDIMENTO.APAGAR.MARQUE_PARA_APAGAR') }}
      </p>

      <p
        v-if="erro"
        role="alert"
        data-erro
        class="flex items-start gap-2 p-3 mb-0 text-sm rounded-lg bg-n-ruby-2 text-n-ruby-11"
      >
        <span
          class="i-lucide-circle-alert size-4 shrink-0 mt-0.5"
          aria-hidden="true"
        />
        {{ $t('CANAIS_DE_ATENDIMENTO.APAGAR.ERRO') }}
      </p>
      <PedirAjudaAEquipe
        v-if="erro && falhas > 1"
        discreto
        prefixo="CANAIS_DE_ATENDIMENTO.CANAL.SUPORTE"
        motivo="APAGAR"
        :caixa="caixa"
      />
    </div>

    <template #footer>
      <!-- "Não apagar" vem primeiro no código: o Tab chega nele antes de "Apagar". No recomeçar, apagar é o que a pessoa
           veio fazer: é o botão principal, e fica em cima no celular. -->
      <div
        ref="rodape"
        class="flex w-full gap-3 sm:flex-row-reverse"
        :class="recomecar ? 'flex-col-reverse' : 'flex-col'"
      >
        <Button
          type="button"
          data-nao-apagar
          :color="recomecar ? 'slate' : 'blue'"
          :variant="recomecar ? 'outline' : 'solid'"
          :label="
            recomecar
              ? $t('CANAIS_DE_ATENDIMENTO.APAGAR.RECOMECAR.VOLTAR')
              : $t('CANAIS_DE_ATENDIMENTO.APAGAR.NAO_APAGAR')
          "
          :disabled="apagando"
          class="w-full min-h-11"
          @click="fechar"
        />
        <Button
          type="submit"
          data-confirmar
          color="ruby"
          :variant="recomecar ? 'solid' : 'faded'"
          :label="
            recomecar
              ? $t('CANAIS_DE_ATENDIMENTO.APAGAR.RECOMECAR.CONFIRMAR')
              : $t('CANAIS_DE_ATENDIMENTO.APAGAR.CONFIRMAR')
          "
          :is-loading="apagando"
          :disabled="!podeApagar || apagando"
          class="w-full min-h-11"
        />
      </div>
    </template>
  </Dialog>
</template>
