import type * as React from 'react'
import type { VariantProps } from 'class-variance-authority'

import { cn } from '../../lib/utils'
import { badgeVariants } from './variants'

export function Badge({
  className,
  variant = 'default',
  ...props
}: React.ComponentProps<'span'> & VariantProps<typeof badgeVariants>) {
  return (
    <span
      data-slot="badge"
      data-variant={variant}
      className={cn(badgeVariants({ variant }), className)}
      {...props}
    />
  )
}
