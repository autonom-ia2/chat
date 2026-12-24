<script setup>
import { computed, ref, watch } from 'vue';
import ConversationApi from 'dashboard/api/inbox/conversation';
import { ehAcaoDeAutomacao } from 'dashboard/helper/automacaoEmPortugues';
import Button from 'dashboard/components-next/button/Button.vue';
import GuidePreviaAutomacao from '../GuidePreviaAutomacao.vue';
import { textoParaCliente } from './mensagemDoCartao';

// O toque que só a pessoa dá (#4086): o que não tem volta espera aqui, em cima da barra, com o que vai acontecer
// escrito. Falar "pode mandar" não vale; só chama a atenção para o botão.
const props = defineProps({
  item: { type: Object, required: true },
  chamar: { type: Boolean, default: false },
  // Com o teclado do celular aberto, sobra pouca tela: a mensagem encolhe e rola. `baixo`: sobra menos ainda.
  compacto: { type: Boolean, default: false },
  baixo: { type: Boolean, default: false },
});
const emit = defineEmits(['confirmar', 'cancelar']);

const mensagem = computed(() => textoParaCliente(props.item.acao));
// O nome vem da conversa de verdade, e não do que o Guia escreveu.
const nome = ref('');
watch(
  () => mensagem.value?.conversaId,
  async id => {
    nome.value = '';
    if (!id) return;
    try {
      const { data } = await ConversationApi.show(id);
      if (id === mensagem.value?.conversaId)
        nome.value = data.meta?.sender?.name || '';
    } catch {
      // Sem o nome, vale a descrição da ação.
    }
  },
  { immediate: true }
);

const paraCliente = computed(() => Boolean(mensagem.value && nome.value));
const executando = computed(() => props.item.acaoEstado === 'executando');
</script>

<template>
  <div
    role="group"
    data-cartao-da-voz
    :aria-label="$t('GUIA_VOZ.CARTAO.CONFIRMAR')"
    class="flex flex-col w-full max-w-[55rem] mx-auto border-2 rounded-2xl border-n-blue-9 bg-n-solid-1 md:flex-row md:items-center md:p-6 md:mb-6"
    :class="
      compacto
        ? ['p-3 mb-2 md:gap-6', baixo ? 'gap-2' : 'gap-3']
        : 'gap-6 p-4 mb-4'
    "
  >
    <div class="flex-1 min-w-0">
      <div class="flex items-baseline justify-between gap-3">
        <h2
          class="min-w-0 mb-0 text-lg font-semibold leading-6 break-words text-n-slate-12"
        >
          {{
            paraCliente
              ? $t('GUIA_VOZ.CARTAO.MANDAR_PARA', { nome })
              : item.acao.descricao.frase
          }}
        </h2>
        <span
          v-if="item.acao.fila?.total > 1"
          data-posicao
          class="text-sm font-semibold shrink-0 tabular-nums text-n-slate-11"
        >
          {{
            $t('GUIA_VOZ.CARTAO.POSICAO', {
              posicao: item.acao.fila.posicao,
              total: item.acao.fila.total,
            })
          }}
        </span>
      </div>
      <!-- Mensagem comprida rola aqui dentro, e os botões continuam à vista. A última linha aparece pela metade: tem
           mais para baixo. Por isso as linhas vão juntas, sem espaço entre os parágrafos. -->
      <div
        tabindex="0"
        class="flex flex-col mt-2 overflow-y-auto text-[0.9375rem] leading-6 break-words whitespace-pre-line text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-9"
        :class="
          compacto
            ? baixo
              ? 'max-h-9'
              : 'max-h-[5.25rem]'
            : 'max-h-[8.25rem] [@media(min-height:800px)]:max-h-[14.25rem]'
        "
      >
        <p v-if="paraCliente" class="mb-0 text-[0.9375rem] leading-6">
          {{ $t('GUIA_VOZ.ENTRE_ASPAS', { fala: mensagem.texto }) }}
        </p>
        <template v-else>
          <!-- Antes do resto: em tela baixa, é o que não pode ficar para depois da rolagem. -->
          <p
            v-if="item.acao.descricao.aviso"
            class="mb-0 text-[0.9375rem] font-medium leading-6 text-n-ruby-11"
          >
            {{ item.acao.descricao.aviso }}
          </p>
          <p
            v-if="item.acao.descricao.detalhe"
            class="mb-0 text-[0.9375rem] leading-6"
          >
            {{ item.acao.descricao.detalhe }}
          </p>
          <GuidePreviaAutomacao
            v-if="ehAcaoDeAutomacao(item.acao.nome)"
            :acao="item.acao"
            class="mt-2"
          />
          <p
            v-else-if="item.acao.descricao.ajustes > 0"
            class="mb-0 text-[0.9375rem] leading-6"
          >
            {{
              $t('AUTONOMIA_GUIDE.ACTION.MORE_ADJUSTMENTS', {
                n: item.acao.descricao.ajustes,
              })
            }}
          </p>
        </template>
      </div>
    </div>
    <div class="flex gap-3">
      <Button
        :label="$t('GUIA_VOZ.CARTAO.AGORA_NAO')"
        :disabled="executando"
        slate
        outline
        class="flex-1 !h-12 !rounded-xl -outline-offset-1 max-[359px]:!px-1 md:min-w-[9rem]"
        data-agora-nao
        @click="emit('cancelar')"
      />
      <Button
        :label="
          paraCliente
            ? $t('GUIA_VOZ.CARTAO.MANDAR')
            : $t('GUIA_VOZ.CARTAO.PODE_FAZER')
        "
        :is-loading="executando"
        :disabled="executando"
        blue
        class="flex-1 !h-12 !rounded-xl max-[359px]:!px-1 md:min-w-[9rem]"
        :class="
          chamar
            ? 'ring-4 ring-n-blue-9/40 motion-safe:animate-[pulse_0.9s_ease-in-out_infinite]'
            : ''
        "
        data-pode-fazer
        @click="emit('confirmar')"
      />
    </div>
  </div>
</template>
